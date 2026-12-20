/* Decodes a DjVu page into separate layers instead of one flat picture.

   djvudec.h is an unchanged copy of dist/djvu.c from https://github.com/kjk/djvudec at commit
   7624a03. It is compiled here, in the same unit, because the layers come from functions that
   are not in its public header. The .h name keeps Xcode from compiling it a second time. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Weverything"
#include "djvudec.h"
#pragma clang diagnostic pop
#include "DjVuLayers.h"
typedef struct {
    uint8_t *bits;
    int w, h;
    size_t row;
} PaperBits;
static void paper_run(void *user, int x0, int x1, int py) {
    PaperBits *b = (PaperBits *)user;
    uint8_t *d;
    if (py < 0 || py >= b->h)
        return;
    if (x0 < 0)
        x0 = 0;
    if (x1 > b->w)
        x1 = b->w;
    if (x0 >= x1)
        return;
    d = b->bits + (size_t)(b->h - 1 - py) * b->row;
    while (x0 < x1 && (x0 & 7)) {
        d[x0 >> 3] |= (uint8_t)(0x80 >> (x0 & 7));
        x0++;
    }
    while (x0 + 8 <= x1) {
        d[x0 >> 3] = 0xff;
        x0 += 8;
    }
    while (x0 < x1) {
        d[x0 >> 3] |= (uint8_t)(0x80 >> (x0 & 7));
        x0++;
    }
}
static uint8_t *paper_iw44(djvu_doc *doc, int page, const char *id, const unsigned char *lut, int *w,
                           int *h) {
    int owned = 0, y;
    uint8_t *raw = NULL, *out = NULL;
    iw_pixmap *pm = djvu_doc_iw44_acquire(doc, page, id, &owned);
    if (!pm)
        return NULL;
    *w = djvu_iw44_width(pm);
    *h = djvu_iw44_height(pm);
    if (*w > 0 && *h > 0 && (double)*w * *h < 4e8) {
        size_t row = (size_t)*w * 3, i;
        raw = malloc(row * *h);
        out = malloc(row * *h);
        if (raw && out && djvu_iw44_render_rgb_raw(pm, raw, 0) == 0) {
            for (y = 0; y < *h; y++)
                memcpy(out + (size_t)y * row, raw + (size_t)(*h - 1 - y) * row, row);
            if (lut)
                for (i = 0; i < row * *h; i++)
                    out[i] = lut[out[i]];
        } else {
            free(out);
            out = NULL;
        }
        free(raw);
    }
    djvu_doc_iw44_release(doc->ctx, pm, owned);
    return out;
}
void PaperLayersFree(PaperLayers *l) {
    int i;
    free(l->mask);
    free(l->bg);
    free(l->fg);
    for (i = 0; i < l->ncolors; i++)
        free(l->inks[i]);
    memset(l, 0, sizeof *l);
}
int PaperLayersDecode(djvu_doc *doc, int page, PaperLayers *out) {
    djvu_page_info info;
    djvu_page_int *pg;
    jb2_image *mask = NULL;
    int owned = 0, i, rc = -1, has_bg, colour;
    size_t row;
    unsigned char table[256], *lut = NULL;
    memset(out, 0, sizeof *out);
    if (djvu_doc_page_info(doc, page, &info) != 0 || info.width <= 0 || info.height <= 0 ||
        (double)info.width * info.height > 4e8)
        return -1;
    pg = &doc->pages[page];
    out->w = info.width;
    out->h = info.height;
    row = ((size_t)out->w + 7) / 8;
    has_bg = djvu_form_bg_iw44_id(doc, pg->form_off) != NULL;
    colour = has_bg || (pg->chunk_flags & (DJVU_PG_FG44 | DJVU_PG_FGBZ));
    if (pg->chunk_flags & DJVU_PG_SJBZ) {
        PaperBits bits = {NULL, out->w, out->h, row};
        if (!(mask = djvu_doc_jb2_mask_acquire(doc, page, &owned)))
            return -1;
        if (colour && !djvu_compose_page_legal(doc, page, mask, out->w, out->h))
            has_bg = colour = 0; /* same rule as ddjvu */
        if (!(bits.bits = out->mask = calloc(row, out->h)))
            goto done;
        for (i = 0; i < mask->nblits; i++) {
            jb2_shape *s = djvu_jb2_get_shape(mask, mask->blits[i].shapeno);
            if (s && djvu_bm_has_pixels(&s->bm))
                djvu_bm_visit_ink_runs(&s->bm, mask->blits[i].left, mask->blits[i].bottom, paper_run, &bits);
        }
    }
    if (colour && compose_gamma_lut(doc, pg->form_off, table))
        lut = table;
    if (has_bg) {
        if (!(out->bg = paper_iw44(doc, page, "BG44", lut, &out->bgw, &out->bgh)))
            goto done;
        if ((out->bgred = djvu_compute_red(out->w, out->h, out->bgw, out->bgh)) < 1)
            goto done;
    }
    if (mask && colour) {
        uint32_t sz;
        const uint8_t *chunk = djvu_form_find_chunk(doc, pg->form_off, "FGbz", &sz, NULL);
        fgbz_palette pal;
        memset(&pal, 0, sizeof pal);
        if (chunk && fgbz_palette_parse(doc->ctx, chunk, sz, &pal) == 0 && pal.palsize > 0) {
            for (i = 0; i < mask->nblits; i++) {
                jb2_shape *s = djvu_jb2_get_shape(mask, mask->blits[i].shapeno);
                int ci = i < pal.ncolor ? pal.colordata[i] : -1, c, slot = -1, best = 1 << 30;
                uint8_t rgb[3] = {0, 0, 0};
                PaperBits bits;
                if (!s || !djvu_bm_has_pixels(&s->bm))
                    continue;
                if (ci >= 0 && ci < pal.palsize) {
                    rgb[0] = pal.pal[ci * 3 + 2];
                    rgb[1] = pal.pal[ci * 3 + 1];
                    rgb[2] = pal.pal[ci * 3];
                }
                if (lut)
                    for (c = 0; c < 3; c++)
                        rgb[c] = lut[rgb[c]];
                for (c = 0; c < out->ncolors; c++) {
                    int a = rgb[0] - out->colors[c][0], b = rgb[1] - out->colors[c][1],
                        d = rgb[2] - out->colors[c][2], e = a * a + b * b + d * d;
                    if (e < best) {
                        best = e;
                        slot = c;
                    }
                }
                if (best && out->ncolors < PAPER_MAX_COLORS) {
                    uint8_t *p = calloc(row, out->h);
                    if (!p) {
                        fgbz_palette_free(doc->ctx, &pal);
                        goto done;
                    }
                    slot = out->ncolors++;
                    memcpy(out->colors[slot], rgb, 3);
                    out->inks[slot] = p;
                }
                bits.bits = out->inks[slot];
                bits.w = out->w;
                bits.h = out->h;
                bits.row = row;
                djvu_bm_visit_ink_runs(&s->bm, mask->blits[i].left, mask->blits[i].bottom, paper_run, &bits);
            }
        } else if (pg->chunk_flags & DJVU_PG_FG44)
            out->fg = paper_iw44(doc, page, "FG44", lut, &out->fgw, &out->fgh);
        fgbz_palette_free(doc->ctx, &pal);
    }
    rc = 0;
done:
    if (mask) {
        /* This looks through the shared dictionaries, which another thread may be adding to. */
        djvu_dict_lock(doc->ctx);
        djvu_doc_jb2_mask_release(doc, mask, owned);
        djvu_dict_unlock(doc->ctx);
    }
    if (rc)
        PaperLayersFree(out);
    return rc;
}
int PaperListedPages(djvu_doc *doc) {
    int i, n = 0;
    for (i = 0; i < doc->ncomp; i++)
        n += doc->comps[i].type == 1;
    return n > doc->npages ? n : doc->npages;
}
int PaperListedIndex(djvu_doc *doc, int page) {
    int i, n = 0;
    if (PaperListedPages(doc) == doc->npages)
        return page;
    for (i = 0; i < doc->ncomp; i++)
        if (doc->comps[i].type == 1) {
            if (doc->comps[i].offset == doc->pages[page].form_off)
                return n;
            n++;
        }
    return page;
}
int PaperNeedsOtherFiles(djvu_doc *doc) {
    uint32_t size, root = doc->root_form_off;
    if (djvu_tag_eq(doc->data + root + 8, "DJVM")) {
        const uint8_t *directory = djvu_form_find_chunk(doc, root, "DIRM", &size, NULL);
        return directory && size > 0 && !(directory[0] & 0x80); /* the top bit means "all in this file" */
    }
    return djvu_form_find_chunk(doc, root, "INCL", NULL, NULL) != NULL;
}
int PaperPageIsCut(djvu_doc *doc, int page) {
    djvu_page_int *p = &doc->pages[page];
    return (uint64_t)p->form_off + 8 + p->form_size > doc->len;
}
