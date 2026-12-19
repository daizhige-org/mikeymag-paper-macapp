#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#define PAPER_MAX_COLORS 64
typedef struct {
    int w, h;      /* unrotated page pixels */
    uint8_t *mask; /* 1 bit per pixel, 1 = ink, top-down, (w+7)/8 per row */
    uint8_t *bg;
    int bgw, bgh, bgred; /* RGB top-down; one sample covers bgred page pixels, anchored bottom-left */
    uint8_t *fg;
    int fgw, fgh; /* RGB top-down ink colours, or NULL */
    int ncolors;
    uint8_t colors[PAPER_MAX_COLORS][3];
    uint8_t *inks[PAPER_MAX_COLORS]; /* palette text: one mask per colour */
} PaperLayers;
struct djvu_doc;
int PaperLayersDecode(struct djvu_doc *doc, int page, PaperLayers *out); /* 0 on success */
void PaperLayersFree(PaperLayers *l);
/* djvudec drops unreadable pages from a damaged file. These give the page count in the directory,
   and where readable page i belongs in it. */
int PaperListedPages(struct djvu_doc *doc);
int PaperListedIndex(struct djvu_doc *doc, int page);
int PaperNeedsOtherFiles(struct djvu_doc *doc);     /* one part of a book that is split into several files */
int PaperPageIsCut(struct djvu_doc *doc, int page); /* data runs past the end of the file */
#ifdef __cplusplus
}
#endif
