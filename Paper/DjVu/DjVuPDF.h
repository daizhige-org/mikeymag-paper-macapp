#pragma once
#include <CoreFoundation/CoreFoundation.h>
#ifdef __cplusplus
extern "C" {
#endif
/// `failed` counts blank pages and pages whose data is cut short.
typedef struct {
    int pages, failed, bitonal, layered, photo;
} DjVuPDFStats;
/// `listed` is the page count to show; `readable` pages of them can be converted. `sound` pages came out well.
typedef struct {
    int listed, readable, converted, sound;
} PaperDjVuProgress;

/// An open DjVu file that is converted to PDF page by page. Opening reads sizes, text, links and
/// the outline of all pages, which is fast. Pictures are slow and come from PaperDjVuConvert.
/// All functions can be called from any thread, but only one PaperDjVuConvert may run at a time.
typedef struct PaperDjVuBook PaperDjVuBook;

/// `needsOtherFiles` is set when the file is only one part of a book split into several files.
PaperDjVuBook *_Nullable PaperDjVuOpen(const char *_Nonnull path, int threads, int *_Nullable needsOtherFiles);
void PaperDjVuClose(PaperDjVuBook *_Nonnull book);
/// Converts up to `limit` more pages, nearest to the focus first, and returns when they are done.
void PaperDjVuConvert(PaperDjVuBook *_Nonnull book, int limit, int threads, bool background);
/// Stops converting for good. A running PaperDjVuConvert returns after the pages it is working on.
void PaperDjVuStop(PaperDjVuBook *_Nonnull book);
/// Sets the page being read (from 0). Returns whether that page is converted.
bool PaperDjVuSetFocus(PaperDjVuBook *_Nonnull book, int page);
bool PaperDjVuIsConverted(PaperDjVuBook *_Nonnull book, int page);
PaperDjVuProgress PaperDjVuGetProgress(PaperDjVuBook *_Nonnull book);
/// Writes the PDF as far as it is converted; the other pages have text and links but no picture.
/// `ready` receives one byte per listed page: 1 if it is as it will stay. With `final`, all pages must
/// be converted; their memory is released, so this works once. NULL if that is not possible.
CFDataRef _Nullable PaperDjVuCopyPDF(PaperDjVuBook *_Nonnull book, bool final, unsigned char *_Nullable ready,
                                     DjVuPDFStats *_Nullable stats);
#ifdef __cplusplus
}
#endif
