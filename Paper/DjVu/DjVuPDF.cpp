#include "DjVuPDF.h"
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <pthread.h>
#include <zlib.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>
#include <functional>
#include <memory>
#include <map>
#include <string>
#include <thread>
#include <vector>
#include <mutex>
#include "djvu.h"
#include "DjVuLayers.h"
using std::string;
using std::vector;
namespace {
typedef vector<unsigned char> Bytes;
struct Word {
    double x0, y0, x1, y1;
    std::u16string text;
    bool space;
};
struct Link {
    double x0, y0, x1, y1;
    string url;
    int page;
};
struct Image {
    string dict, data;
}; // PDF stream dictionary entries + body
// What a page looks like. This is the slow part, so it is filled in page by page.
struct Picture {
    bool ok = false, cut = false;
    int kind = 0;
    double bw = 0, bh = 0;
    Image base, fore, mask;
    vector<std::pair<string, Image>> inks;
};
// What is known about every page as soon as the book is open.
struct Page {
    int w = 612, h = 792, dpi = 72, rotate = 0;
    vector<Word> words;
    vector<Link> links;
    string text; // compressed PDF content with the invisible words
    Picture picture;
};

/// At most three decimals. Unlike printf this takes no lock, so threads do not wait for each other.
string num(double v) {
    if (!(std::fabs(v) < 1e12))
        return "0";
    long long n = std::llrint(v * 1000);
    string s = std::to_string(std::llabs(n) / 1000);
    if (int f = (int)(std::llabs(n) % 1000)) {
        char d[] = {'.', char('0' + f / 100), char('0' + f / 10 % 10), char('0' + f % 10)};
        s.append(d, f % 10 ? 4 : f % 100 ? 3 : 2);
    }
    return n < 0 ? "-" + s : s;
}
string str(long v) {
    return std::to_string(v);
}

string encode(CGImageRef image, CFStringRef type, CFDictionaryRef options) {
    CFMutableDataRef data = CFDataCreateMutable(nullptr, 0);
    CGImageDestinationRef out = CGImageDestinationCreateWithData(data, type, 1, nullptr);
    CGImageDestinationAddImage(out, image, options);
    string result;
    if (CGImageDestinationFinalize(out))
        result.assign((const char *)CFDataGetBytePtr(data), CFDataGetLength(data));
    CFRelease(out);
    CFRelease(data);
    return result;
}
CGImageRef wrap(const Bytes &px, int w, int h, int bits, size_t row) {
    CFDataRef data = CFDataCreateWithBytesNoCopy(nullptr, px.data(), px.size(), kCFAllocatorNull);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGColorSpaceRef space = bits == 24 ? CGColorSpaceCreateDeviceRGB() : CGColorSpaceCreateDeviceGray();
    CGImageRef image = CGImageCreate(w, h, bits == 24 ? 8 : 1, bits, row, space, kCGBitmapByteOrderDefault,
                                     provider, nullptr, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    CFRelease(data);
    return image;
}
// ImageIO writes one-strip little- or big-endian TIFF; lift the raw G4 strip out of it.
bool g4(const Bytes &bits, int w, int h, size_t row, Image &out, bool mask) {
    int four = 4;
    CFNumberRef n = CFNumberCreate(nullptr, kCFNumberIntType, &four);
    const void *k1[] = {kCGImagePropertyTIFFCompression}, *v1[] = {n};
    CFDictionaryRef tiff = CFDictionaryCreate(nullptr, k1, v1, 1, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    const void *k2[] = {kCGImagePropertyTIFFDictionary}, *v2[] = {tiff};
    CFDictionaryRef opts = CFDictionaryCreate(nullptr, k2, v2, 1, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    CGImageRef image = wrap(bits, w, h, 1, row);
    string t = encode(image, CFSTR("public.tiff"), opts);
    CGImageRelease(image);
    CFRelease(opts);
    CFRelease(tiff);
    CFRelease(n);
    if (t.size() < 8)
        return false;
    const unsigned char *p = (const unsigned char *)t.data();
    bool le = p[0] == 'I';
    auto u16 = [&](size_t o) -> uint32_t {
        return o + 2 > t.size() ? 0 : le ? p[o] | p[o + 1] << 8 : p[o] << 8 | p[o + 1];
    };
    auto u32 = [&](size_t o) -> uint32_t {
        return le ? u16(o) | u16(o + 2) << 16 : u16(o) << 16 | u16(o + 2);
    };
    size_t ifd = u32(4), off = 0, len = 0;
    uint32_t strips = 0, comp = 0, fill = 1;
    for (uint32_t i = 0, c = u16(ifd); i < c; i++) {
        size_t e = ifd + 2 + i * 12;
        uint32_t tag = u16(e), type = u16(e + 2), v = type == 3 ? u16(e + 8) : u32(e + 8);
        if (tag == 259)
            comp = v;
        if (tag == 266)
            fill = v;
        if (tag == 273) {
            off = v;
            strips = u32(e + 4);
        }
        if (tag == 279)
            len = v;
    }
    if (comp != 4 || strips != 1 || fill != 1 || off + len > t.size() || !len)
        return false;
    out.data = t.substr(off, len);
    out.dict = "/Width " + str(w) + " /Height " + str(h) +
               " /BitsPerComponent 1 /Filter /CCITTFaxDecode /DecodeParms << /K -1 /Columns " + str(w) +
               " /Rows " + str(h) + " >>" + (mask ? " /ImageMask true" : " /ColorSpace /DeviceGray");
    return true;
}
bool jpeg(const Bytes &rgb, int w, int h, double quality, Image &out) {
    CFNumberRef q = CFNumberCreate(nullptr, kCFNumberDoubleType, &quality);
    const void *k[] = {kCGImageDestinationLossyCompressionQuality}, *v[] = {q};
    CFDictionaryRef opts = CFDictionaryCreate(nullptr, k, v, 1, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    CGImageRef image = wrap(rgb, w, h, 24, (size_t)w * 3);
    out.data = encode(image, CFSTR("public.jpeg"), opts);
    CGImageRelease(image);
    CFRelease(opts);
    CFRelease(q);
    out.dict = "/Width " + str(w) + " /Height " + str(h) +
               " /BitsPerComponent 8 /ColorSpace /DeviceRGB /Filter /DCTDecode";
    return !out.data.empty();
}
bool measure(djvu_doc *doc, int index, Page &out) {
    djvu_page_info info;
    if (djvu_doc_page_info(doc, index, &info) != 0 || info.width <= 0 || info.height <= 0)
        return false;
    out.w = info.width;
    out.h = info.height;
    out.dpi = info.dpi < 25 || info.dpi > 6000 ? 300 : info.dpi;
    out.rotate = (360 - info.rotation) % 360;
    return true;
}
bool draw(djvu_doc *doc, int index, Picture &out) {
    PaperLayers l;
    if (PaperLayersDecode(doc, index, &l) != 0)
        return false;
    int w = l.w, h = l.h;
    size_t row = ((size_t)w + 7) / 8;
    bool ok = true;
    auto bits = [&](const uint8_t *p, Image &to, bool stencil) {
        Bytes b(p, p + row * h);
        return g4(b, w, h, row, to, stencil);
    };
    out.bw = w;
    out.bh = h;
    out.kind = !l.mask ? 3 : l.bg || l.fg || l.ncolors ? 2 : 1;
    if (out.kind == 1)
        ok = bits(l.mask, out.base, false);
    else {
        if (l.bg) {
            out.bw = (double)l.bgw * l.bgred;
            out.bh = (double)l.bgh * l.bgred;
            ok = jpeg(Bytes(l.bg, l.bg + (size_t)l.bgw * l.bgh * 3), l.bgw, l.bgh, 0.8, out.base);
        }
        if (ok && l.ncolors)
            for (int i = 0; i < l.ncolors && ok; i++) {
                Image m;
                ok = bits(l.inks[i], m, true);
                out.inks.emplace_back(num(l.colors[i][0] / 255.0) + " " + num(l.colors[i][1] / 255.0) + " " +
                                          num(l.colors[i][2] / 255.0) + " rg ",
                                      std::move(m));
            }
        else if (ok && l.fg)
            ok = jpeg(Bytes(l.fg, l.fg + (size_t)l.fgw * l.fgh * 3), l.fgw, l.fgh, 0.9, out.fore) &&
                 bits(l.mask, out.mask, true);
        else if (ok && l.mask) {
            Image m;
            ok = bits(l.mask, m, true);
            out.inks.emplace_back("0 0 0 rg ", std::move(m));
        }
    }
    PaperLayersFree(&l);
    return ok;
}

std::u16string utf16(const char *s) {
    std::u16string o;
    const unsigned char *p = (const unsigned char *)s;
    while (*p) {
        uint32_t c = *p++;
        int more = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
        if (c >= 0x80) {
            if (!more)
                continue;
            c &= 0x3F >> more;
        }
        while (more-- && (*p & 0xC0) == 0x80)
            c = c << 6 | (*p++ & 0x3F);
        if (c < 32)
            c = ' ';
        if (c > 0x10FFFF || (c >= 0xD800 && c < 0xE000))
            continue;
        if (c >= 0x10000) {
            c -= 0x10000;
            o += (char16_t)(0xD800 + (c >> 10));
            o += (char16_t)(0xDC00 + (c & 0x3FF));
        } else
            o += (char16_t)c;
    }
    return o;
}
void readText(const djvu_text_zone *z, int h, vector<Word> &out) {
    if (z->nchildren && z->type < DJVU_ZONE_WORD) {
        for (int i = 0; i < z->nchildren; i++)
            readText(&z->children[i], h, out);
        return;
    }
    auto t = utf16(z->text ? z->text : "");
    while (!t.empty() && t.back() == ' ')
        t.pop_back();
    while (!t.empty() && t[0] == ' ')
        t.erase(0, 1);
    if (!t.empty() && z->w > 0 && z->h > 0)
        out.push_back(
            {(double)z->x, (double)h - z->y - z->h, (double)z->x + z->w, (double)h - z->y, t, false});
}

string squeeze(const string &data) {
    uLongf n = compressBound(data.size());
    string z(n, 0);
    compress2((Bytef *)&z[0], &n, (const Bytef *)data.data(), data.size(), 6);
    z.resize(n);
    return z;
}
void parallel(int count, int threads, const std::function<void(int)> &work) {
    std::atomic<int> next{0};
    vector<std::thread> pool;
    for (int t = 0; t < std::max(1, std::min(threads, count)); t++)
        pool.emplace_back([&] {
            for (int i; (i = next++) < count;)
                work(i);
        });
    for (auto &t : pool)
        t.join();
}

struct Writer {
    string out = "%PDF-1.6\n%\xE2\xE3\xCF\xD3\n";
    vector<size_t> at{0};
    int reserve() {
        at.push_back(0);
        return (int)at.size() - 1;
    }
    void put(int id, const string &body) {
        at[id] = out.size();
        out += str(id) + " 0 obj\n" + body + "\nendobj\n";
    }
    void stream(int id, const string &dict, const string &data) {
        at[id] = out.size();
        out += str(id) + " 0 obj\n<< " + dict + " /Length " + str(data.size()) + " >>\nstream\n";
        out += data;
        out += "\nendstream\nendobj\n";
    }
    void deflated(int id, const string &dict, const string &data) {
        compressed(id, dict, squeeze(data));
    }
    void compressed(int id, const string &dict, const string &data) {
        stream(id, dict + " /Filter /FlateDecode", data);
    }
};
string hex(const std::u16string &t) {
    string o;
    char b[8];
    for (char16_t c : t) {
        snprintf(b, sizeof b, "%04X", c);
        o += b;
    }
    return o;
}
string literal(const string &s) {
    string o = "(";
    for (char c : s) {
        if (c == '(' || c == ')' || c == '\\')
            o += '\\';
        if ((unsigned char)c >= 32)
            o += c;
    }
    return o + ")";
}
/// Gives a font code to every character of the book.
void numberCharacters(const vector<Page> &pages, std::map<std::u16string, int> &codes) {
    vector<bool> seen(0x10000);
    auto add = [&](const std::u16string &g) {
        if (codes.size() < 65000)
            codes.emplace(g, (int)codes.size() + 1);
    };
    add(u" ");
    for (auto &p : pages)
        for (auto &w : p.words)
            for (size_t j = 0; j < w.text.size(); j++) {
                char16_t t = w.text[j];
                if (t >= 0xD800 && t < 0xDC00 && j + 1 < w.text.size())
                    add({t, w.text[++j]});
                else if (!seen[t]) {
                    seen[t] = true;
                    add({t});
                }
            }
}
string textContent(const Page &p, const std::map<std::u16string, int> &codes) {
    double k = 72.0 / p.dpi;
    string c;
    c += "BT 3 Tr\n";
    auto emit = [&](const std::u16string &t, double x0, double y0, double x1, double y1) {
        string h;
        int n = 0;
        for (size_t j = 0; j < t.size(); j++) {
            std::u16string g(1, t[j]);
            if (t[j] >= 0xD800 && t[j] < 0xDC00 && j + 1 < t.size())
                g += t[++j];
            auto it = codes.find(g);
            if (it == codes.end())
                continue;
            for (int shift = 12; shift >= 0; shift -= 4)
                h += "0123456789ABCDEF"[it->second >> shift & 15];
            n++;
        }
        double size = (y1 - y0) * k;
        if (!n || size <= 0 || x1 <= x0)
            return;
        c += "/T " + num(size) + " Tf " + num(100 * (x1 - x0) * k / (n * size)) + " Tz 1 0 0 1 " +
             num(x0 * k) + " " + num(y0 * k + 0.2 * size) + " Tm <" + h + "> Tj\n";
    };
    for (size_t j = 0; j < p.words.size(); j++) {
        const Word &a = p.words[j];
        double bw = a.x1 - a.x0, bh = a.y1 - a.y0;
        vector<std::u16string> g;
        for (size_t q = 0; q < a.text.size(); q++) {
            g.emplace_back(1, a.text[q]);
            if (a.text[q] >= 0xD800 && a.text[q] < 0xDC00 && q + 1 < a.text.size())
                g.back() += a.text[++q];
        }
        if (g.size() > 1 && bh > bw * 1.5 && a.text[0] >= 0x2E80) {
            for (size_t q = 0; q < g.size(); q++)
                emit(g[q], a.x0, a.y1 - bh * (q + 1) / g.size(), a.x1, a.y1 - bh * q / g.size());
            continue;
        }
        auto han = [](char16_t c) {
            return c >= 0x2E80 && c < 0xFB00;
        };
        std::u16string run = a.text;
        while (j + 1 < p.words.size()) {
            const Word &n = p.words[j + 1];
            if (n.x0 != a.x0 || n.x1 != a.x1 || n.y0 != a.y0 || n.y1 != a.y1)
                break;
            if (!han(run.back()) || !han(n.text[0]))
                run += u' ';
            run += n.text;
            j++;
        }
        bool gap = false;
        if (j + 1 < p.words.size()) {
            const Word &n = p.words[j + 1];
            gap = n.x0 - a.x1 > 0.1 * bh;
            if (!gap && n.x0 >= a.x0 && n.y0 < a.y1 && n.y1 > a.y0 && !han(run.back()) &&
                !han(n.text[0]))
                run += u' ';
        }
        emit(run, a.x0, a.y0, a.x1, a.y1);
        if (gap) {
            const Word &n = p.words[j + 1];
            if (n.x0 - a.x1 > 0.1 * bh && n.y0 < a.y1 && n.y1 > a.y0)
                emit(u" ", a.x1, a.y0, n.x0, a.y1);
        }
    }
    c += "ET\n";
    return c;
}
} // namespace

struct PaperDjVuBook {
    enum State : char { Waiting, Working, Ready };
    string bytes;
    std::recursive_mutex contextLock;
    djvu_ctx *ctx = nullptr;
    djvu_doc *doc = nullptr;
    int readable = 0, total = 0; // pages in the file, and pages its directory lists
    vector<int> slot;            // readable page -> listed page
    vector<Page> pages;          // by listed page
    std::map<std::u16string, int> codes;
    // Everything above is fixed once the book is open, except each page's picture: that is written
    // once, under the lock, when its state becomes Ready.
    std::mutex lock;
    vector<State> state;
    int done = 0, sound = 0, focus = 0;
    bool stopped = false, released = false;
    ~PaperDjVuBook() {
        if (doc)
            djvu_doc_close(doc);
        if (ctx)
            djvu_ctx_free(ctx);
    }
};

static std::unique_ptr<PaperDjVuBook> openBook(const char *path, int threads, int *needsOtherFiles) {
    auto book = std::make_unique<PaperDjVuBook>();
    string &bytes = book->bytes;
    if (FILE *f = fopen(path, "rb")) {
        char b[65536];
        size_t n;
        while ((n = fread(b, 1, sizeof b, f)) > 0)
            bytes.append(b, n);
        fclose(f);
    }
    if (bytes.size() < 16 || bytes.size() > INT32_MAX || bytes.compare(0, 8, "AT&TFORM"))
        return nullptr;
    djvu_init();
    book->ctx = djvu_ctx_new(
        nullptr, nullptr, [](void *u, void *) { ((std::recursive_mutex *)u)->lock(); },
        [](void *u, void *) { ((std::recursive_mutex *)u)->unlock(); }, nullptr, &book->contextLock);
    if (!book->ctx)
        return nullptr;
    book->doc = djvu_doc_open(book->ctx, (const uint8_t *)bytes.data(), bytes.size());
    if (!book->doc)
        return nullptr;
    djvu_doc *doc = book->doc;
    djvu_ctx *ctx = book->ctx;
    if (needsOtherFiles)
        *needsOtherFiles = PaperNeedsOtherFiles(doc);
    int readable = book->readable = djvu_doc_page_count(doc);
    if (readable < 1)
        return nullptr;
    int total = book->total = PaperListedPages(doc);
    vector<int> &slot = book->slot;
    for (int i = 0; i < readable; i++)
        slot.push_back(PaperListedIndex(doc, i));
    vector<Page> &pages = book->pages;
    pages.resize(total);
    book->state.assign(readable, PaperDjVuBook::Waiting);
    vector<char> measured(total);
    parallel(readable, threads, [&](int i) {
        Page &p = pages[slot[i]];
        try {
            measured[slot[i]] = measure(doc, i, p);
            if (auto *z = djvu_page_text_get_zones(doc, i)) {
                if (z->root)
                    readText(z->root, p.h, p.words);
                djvu_text_zones_destroy(ctx, z);
            }
            if (auto *l = djvu_page_get_links(doc, i)) {
                for (int j = 0; j < l->nlinks; j++) {
                    auto &k = l->links[j];
                    string u = k.url ? k.url : "";
                    int to = -1;
                    if (u.size() > 1 && u[0] == '#') {
                        to = djvu_doc_page_by_name(doc, u.c_str());
                        if (to >= 0)
                            to = slot[to];
                        else {
                            char *end;
                            long v = strtol(u.c_str() + 1, &end, 10);
                            if (!*end && v >= 1 && v <= total)
                                to = (int)v - 1;
                        }
                    }
                    p.links.push_back({(double)k.x, (double)p.h - k.y - k.h, (double)k.x + k.w,
                                       (double)p.h - k.y, u, to});
                }
                djvu_page_links_destroy(ctx, l);
            }
        } catch (...) {
        }
    });
    // Pages without a size of their own look like the first page that has one.
    auto first = std::find(measured.begin(), measured.end(), 1);
    if (first != measured.end()) {
        const Page &sample = pages[first - measured.begin()];
        for (int i = 0; i < total; i++)
            if (!measured[i]) {
                pages[i].w = sample.w;
                pages[i].h = sample.h;
                pages[i].dpi = sample.dpi;
                pages[i].rotate = sample.rotate;
            }
    }
    numberCharacters(pages, book->codes);
    parallel(total, threads, [&](int i) {
        Page &p = pages[i];
        if (!p.words.empty())
            p.text = squeeze(textContent(p, book->codes));
        vector<Word>().swap(p.words);
    });
    return book;
}

static void convertPages(PaperDjVuBook &book, int limit, int threads, bool background) {
    const int workers = std::max(1, std::min(threads, limit)); // `limit` is shared from here on
    // Nearest waiting page to the one being read, or -1. Later pages go first.
    auto take = [&]() -> int {
        std::lock_guard<std::mutex> hold(book.lock);
        if (book.stopped || limit <= 0)
            return -1;
        for (int d = 0; d < book.readable; d++)
            for (int i : {book.focus + d, book.focus - d})
                if (i >= 0 && i < book.readable && book.state[i] == PaperDjVuBook::Waiting) {
                    book.state[i] = PaperDjVuBook::Working;
                    limit--;
                    return i;
                }
        return -1;
    };
    vector<std::thread> pool;
    for (int t = 0; t < workers; t++)
        pool.emplace_back([&] {
            pthread_set_qos_class_self_np(background ? QOS_CLASS_UTILITY : QOS_CLASS_USER_INITIATED, 0);
            for (int i; (i = take()) >= 0;) {
                Picture picture;
                try {
                    picture.ok = draw(book.doc, i, picture);
                } catch (...) {
                    picture = Picture();
                }
                picture.cut = PaperPageIsCut(book.doc, i);
                std::lock_guard<std::mutex> hold(book.lock);
                book.sound += picture.ok;
                book.pages[book.slot[i]].picture = std::move(picture);
                book.state[i] = PaperDjVuBook::Ready;
                book.done++;
            }
        });
    for (auto &t : pool)
        t.join();
}

/// `ready` receives one byte per listed page. `final` gives up the pictures while writing them.
static CFDataRef writeBook(PaperDjVuBook &book, bool final, unsigned char *ready, DjVuPDFStats *stats) {
    int total = book.total, readable = book.readable;
    vector<int> &slot = book.slot;
    vector<Page> &pages = book.pages;
    djvu_ctx *ctx = book.ctx;
    vector<char> has(total, 1); // listed pages that are not in the file have nothing to wait for
    {
        std::lock_guard<std::mutex> hold(book.lock);
        if (book.released || (final && (book.done < readable || !book.sound)))
            return nullptr;
        for (int i = 0; i < readable; i++)
            has[slot[i]] = book.state[i] == PaperDjVuBook::Ready;
        book.released = final;
    }
    if (ready)
        std::copy(has.begin(), has.end(), ready);
    static const Picture blank;
    std::unique_ptr<djvu_outline_item, std::function<void(djvu_outline_item *)>> outline(
        djvu_doc_outline(book.doc), [ctx](djvu_outline_item *o) {
            if (o)
                djvu_outline_destroy(ctx, o);
        });
    Writer w;
    int catalog = w.reserve(), tree = w.reserve(), font = w.reserve(), cid = w.reserve(), desc = w.reserve(),
        uni = w.reserve();
    vector<int> ids;
    for (int i = 0; i < total; i++)
        ids.push_back(w.reserve());
    string kids;
    DjVuPDFStats s = {total, 0, 0, 0, 0};
    for (int i = 0; i < total; i++) {
        Page &page = pages[i];
        const Picture &p = has[i] ? page.picture : blank;
        double k = 72.0 / page.dpi, W = page.w * k, H = page.h * k;
        string res, c;
        if (!p.ok || p.cut)
            s.failed++;
        else if (p.kind == 1)
            s.bitonal++;
        else if (p.kind == 2)
            s.layered++;
        else
            s.photo++;
        string place = "q " + num(W) + " 0 0 " + num(H) + " 0 0 cm ";
        string ground = "q " + num(p.bw * k) + " 0 0 " + num(p.bh * k) + " 0 0 cm ";
        if (p.ok && !p.base.data.empty()) {
            int id = w.reserve();
            w.stream(id, "/Type /XObject /Subtype /Image " + p.base.dict, p.base.data);
            res += "/B " + str(id) + " 0 R ";
            c += ground + "/B Do Q\n";
        }
        if (p.ok)
            for (size_t j = 0; j < p.inks.size(); j++) {
                int id = w.reserve();
                w.stream(id, "/Type /XObject /Subtype /Image " + p.inks[j].second.dict,
                         p.inks[j].second.data);
                res += "/S" + str(j) + " " + str(id) + " 0 R ";
                c += place + p.inks[j].first + "/S" + str(j) + " Do Q\n";
            }
        if (p.ok && !p.fore.data.empty()) {
            int m = w.reserve(), id = w.reserve();
            w.stream(m, "/Type /XObject /Subtype /Image " + p.mask.dict, p.mask.data);
            w.stream(id, "/Type /XObject /Subtype /Image " + p.fore.dict + " /Mask " + str(m) + " 0 R",
                     p.fore.data);
            res += "/F " + str(id) + " 0 R ";
            c += place + "/F Do Q\n";
        }
        if (!has[i]) { // three grey dots: this page is still being prepared
            c += "q 0.8 g ";
            for (int d = -1; d <= 1; d++)
                c += num(W / 2 + d * 14 - 3) + " " + num(H / 2 - 3) + " 6 6 re ";
            c += "f Q\n";
        }
        string annots;
        for (auto &l : page.links) {
            int to = l.page;
            bool web = l.url.compare(0, 7, "http://") == 0 || l.url.compare(0, 8, "https://") == 0 ||
                       l.url.compare(0, 7, "mailto:") == 0;
            if (to < 0 && !web)
                continue;
            int id = w.reserve();
            w.put(id, "<< /Type /Annot /Subtype /Link /Border [0 0 0] /Rect [" + num(l.x0 * k) + " " +
                          num(l.y0 * k) + " " + num(l.x1 * k) + " " + num(l.y1 * k) + "] " +
                          (to >= 0 ? "/Dest [" + str(ids[to]) + " 0 R /XYZ null null null]"
                                   : "/A << /S /URI /URI " + literal(l.url) + " >>") +
                          " >>");
            annots += str(id) + " 0 R ";
        }
        int content = w.reserve(), text = page.text.empty() ? 0 : w.reserve();
        w.deflated(content, "", c);
        if (text)
            w.compressed(text, "", page.text);
        w.put(ids[i], "<< /Type /Page /Parent " + str(tree) + " 0 R /MediaBox [0 0 " + num(W) + " " + num(H) +
                          "] /Rotate " + str(page.rotate) + " /Resources << /XObject << " + res +
                          ">> /Font << /T " + str(font) + " 0 R >> >> /Contents [" + str(content) + " 0 R" +
                          (text ? " " + str(text) + " 0 R]" : "]") +
                          (annots.empty() ? "" : " /Annots [" + annots + "]") + " >>");
        kids += str(ids[i]) + " 0 R ";
        if (final)
            page.picture = Picture();
    }
    w.put(tree, "<< /Type /Pages /Count " + str(total) + " /Kids [" + kids + "] >>");
    w.put(
        font,
        "<< /Type /Font /Subtype /Type0 /BaseFont /PaperInvisible /Encoding /Identity-H /DescendantFonts [" +
            str(cid) + " 0 R] /ToUnicode " + str(uni) + " 0 R >>");
    w.put(cid,
          "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /PaperInvisible /CIDSystemInfo << /Registry "
          "(Adobe) /Ordering (Identity) /Supplement 0 >> /DW 1000 /CIDToGIDMap /Identity /FontDescriptor " +
              str(desc) + " 0 R >>");
    w.put(desc, "<< /Type /FontDescriptor /FontName /PaperInvisible /Flags 4 /FontBBox [0 -200 1000 800] "
                "/ItalicAngle 0 /Ascent 800 /Descent -200 /CapHeight 800 /StemV 80 >>");
    string cmap = "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CMapName /PaperUnicode "
                  "def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n";
    int n = 0;
    string block;
    char b[16];
    auto flush = [&] {
        if (n)
            cmap += str(n) + " beginbfchar\n" + block + "endbfchar\n";
        n = 0;
        block.clear();
    };
    for (auto &it : book.codes) {
        snprintf(b, sizeof b, "<%04X> <", it.second);
        block += b + hex(it.first) + ">\n";
        if (++n == 100)
            flush();
    }
    flush();
    w.deflated(uni, "", cmap + "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n");
    int root = 0;
    std::function<std::pair<int, int>(const djvu_outline_item *, int, int)> put =
        [&](const djvu_outline_item *o, int parent, int depth) {
            vector<int> id;
            for (int i = 0; i < o->nchildren; i++)
                id.push_back(w.reserve());
            for (int i = 0; i < o->nchildren; i++) {
                auto &c = o->children[i];
                auto kids = c.nchildren && depth < 32 ? put(&c, id[i], depth + 1) : std::make_pair(0, 0);
                int to = c.page_no >= 0 && c.page_no < readable ? slot[c.page_no] : -1;
                if (to < 0 && c.url && c.url[0] == '#') {
                    char *end;
                    long v = strtol(c.url + 1, &end, 10);
                    if (c.url[1] && !*end)
                        to = (int)v - 1;
                }
                w.put(id[i],
                      "<< /Title <FEFF" + hex(utf16(c.title ? c.title : "")) + "> /Parent " + str(parent) +
                          " 0 R" +
                          (to >= 0 && to < total ? " /Dest [" + str(ids[to]) + " 0 R /XYZ null null null]"
                                                 : "") +
                          (i ? " /Prev " + str(id[i - 1]) + " 0 R" : "") +
                          (i + 1 < o->nchildren ? " /Next " + str(id[i + 1]) + " 0 R" : "") +
                          (kids.first ? " /First " + str(kids.first) + " 0 R /Last " + str(kids.second) +
                                            " 0 R /Count -" + str(c.nchildren)
                                      : "") +
                          " >>");
            }
            return std::make_pair(id.front(), id.back());
        };
    if (outline && outline->nchildren) {
        root = w.reserve();
        auto r = put(outline.get(), root, 0);
        w.put(root, "<< /Type /Outlines /First " + str(r.first) + " 0 R /Last " + str(r.second) +
                        " 0 R /Count " + str(outline->nchildren) + " >>");
    }
    w.put(catalog, "<< /Type /Catalog /Pages " + str(tree) + " 0 R" +
                       (root ? " /Outlines " + str(root) + " 0 R" : "") + " >>");
    size_t xref = w.out.size();
    w.out += "xref\n0 " + str(w.at.size()) + "\n0000000000 65535 f \n";
    char line[32];
    for (size_t i = 1; i < w.at.size(); i++) {
        snprintf(line, sizeof line, "%010zu 00000 n \n", w.at[i]);
        w.out += line;
    }
    w.out += "trailer\n<< /Size " + str(w.at.size()) + " /Root " + str(catalog) + " 0 R >>\nstartxref\n" +
             str(xref) + "\n%%EOF\n";
    if (stats)
        *stats = s;
    return CFDataCreate(nullptr, (const UInt8 *)w.out.data(), w.out.size());
}

// C++ errors must not reach Swift.
PaperDjVuBook *PaperDjVuOpen(const char *path, int threads, int *needsOtherFiles) {
    if (needsOtherFiles)
        *needsOtherFiles = 0;
    try {
        return openBook(path, threads, needsOtherFiles).release();
    } catch (...) {
        return nullptr;
    }
}
void PaperDjVuClose(PaperDjVuBook *book) {
    delete book;
}
void PaperDjVuConvert(PaperDjVuBook *book, int limit, int threads, bool background) {
    try {
        convertPages(*book, limit, threads, background);
    } catch (...) {
    }
}
void PaperDjVuStop(PaperDjVuBook *book) {
    std::lock_guard<std::mutex> hold(book->lock);
    book->stopped = true;
}
bool PaperDjVuSetFocus(PaperDjVuBook *book, int page) {
    std::lock_guard<std::mutex> hold(book->lock);
    int i = (int)(std::lower_bound(book->slot.begin(), book->slot.end(), page) - book->slot.begin());
    book->focus = std::min(i, book->readable - 1);
    return book->state[book->focus] == PaperDjVuBook::Ready;
}
bool PaperDjVuIsConverted(PaperDjVuBook *book, int page) {
    std::lock_guard<std::mutex> hold(book->lock);
    auto i = std::lower_bound(book->slot.begin(), book->slot.end(), page);
    return i == book->slot.end() || *i != page || book->state[i - book->slot.begin()] == PaperDjVuBook::Ready;
}
PaperDjVuProgress PaperDjVuGetProgress(PaperDjVuBook *book) {
    std::lock_guard<std::mutex> hold(book->lock);
    return {book->total, book->readable, book->done, book->sound};
}
CFDataRef PaperDjVuCopyPDF(PaperDjVuBook *book, bool final, unsigned char *ready, DjVuPDFStats *stats) {
    try {
        return writeBook(*book, final, ready, stats);
    } catch (...) {
        return nullptr;
    }
}
