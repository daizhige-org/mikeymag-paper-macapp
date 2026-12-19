#pragma once
#include <CoreFoundation/CoreFoundation.h>
#ifdef __cplusplus
extern "C" {
#endif
/// `needsOtherFiles` is set when the file is only one part of a book split into several files.
typedef struct {
    int pages, failed, bitonal, layered, photo, needsOtherFiles;
} DjVuPDFStats;
/// `failed` counts blank pages and pages whose data is cut short. Returns NULL if no page is readable.
/// Converts a DjVu file to PDF. `progress` may be called from any thread; returning false cancels.
CFDataRef _Nullable DjVuCreatePDF(const char *_Nonnull path, int threads,
                                  bool (*_Nullable progress)(int done, int total, void *_Nullable context),
                                  void *_Nullable context, DjVuPDFStats *_Nullable stats);
#ifdef __cplusplus
}
#endif
