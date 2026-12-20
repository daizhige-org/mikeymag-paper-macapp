#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$(mktemp -d /tmp/Paper-regressions.XXXXXX)"
sources=(
    Paper/AnnotationTool.swift
    Paper/AnnotationDrawingOverlay.swift
    Paper/LaserPointer.swift
    Paper/TextAnnotationPresentation.swift
    Paper/TextAnnotation.swift
    Paper/TextAnnotationController.swift
    Paper/PDFLinkPreviewView.swift
    Paper/PDFDisplaySession.swift
    Paper/PDFTextSearch.swift
    Paper/PDFSelectionText.swift
    Paper/ReadingPositionStore.swift
    Paper/TeXPreview.swift
    Paper/PDFDocumentStore.swift
    Paper/RtexBridge.swift
    Paper/RtexPDFRenderer.swift
    Paper/PDFRegionSelectionController.swift
    Paper/PDFRegionSnapshot.swift
    Paper/PDFImageInteraction.swift
    Paper/OCRConfiguration.swift
    Paper/OCRCredentialVault.swift
    Paper/OCRHTTPTransport.swift
    Paper/OCRRecognitionService.swift
    Paper/OCRRecognitionController.swift
    Paper/TranslationService.swift
    Paper/TranslationSettings.swift
    Paper/PDFTranslationController.swift
    Paper/PDFKitView.swift
    Paper/MathFormulaRenderer.swift
    Paper/MathTextAttachment.swift
    Paper/TextMarkup.swift
    Paper/TextAnnotationContent.swift
)
if [ "$#" -eq 0 ]; then
    node Tests/TeXExtensionRegression.cjs
    set -- TeXPreviewRegression RtexPreviewRegression RtexTransportRegression OCRSettingsRegression OCRRequestRegression OCRRecognitionRegression TranslationRegression PDFRegionImageRegression RegionFavoriteRegression PDFRegionSelectionRegression PDFRegionEditingRegression PDFRegionToolbarRegression PDFTextSearchRegression PDFScrollingRegression TextAnnotationSelectionRegression AnnotationHandoffRegression \
        PDFReadingInteractionRegression PDFReaderV3Regression PDFNativeLayerProbe AnnotationRenderingRegression AnnotationSharpnessRegression LiveDrawingRegression LaserPointerRegression ReaderWindowCloseRegression ReaderFileMenuRegression PDFAnnotationSaveRegression \
        TextAnnotationRegression TextAnnotationInteractionRegression TextAnnotationHostingRegression TextAnnotationFillRegression \
        MathAnnotationRegression MathLayoutRegression
fi
for test in "$@"; do
    compileSources=("${sources[@]}")
    if [ "$test" = RtexTransportRegression ]; then
        compileSources=(Paper/RtexBridge.swift Paper/RtexPDFRenderer.swift)
    fi
    if [ "$test" = OCRSettingsRegression ]; then
        compileSources=(Paper/OCRConfiguration.swift Paper/OCRCredentialVault.swift Paper/OCRSettingsModel.swift Paper/OCRSettingsView.swift Paper/OCRSettingsWindowController.swift)
    fi
    if [ "$test" = OCRRequestRegression ]; then
        compileSources=(Paper/OCRConfiguration.swift Paper/OCRHTTPTransport.swift Paper/OCRRecognitionService.swift)
    fi
    if [ "$test" = PDFTextSearchRegression ]; then
        compileSources=(Paper/PDFTextSearch.swift)
    fi
    if [ "$test" = ReaderWindowCloseRegression ]; then
        compileSources=(Paper/ReaderWindowCloseGuard.swift)
    fi
    if [ "$test" = ReaderFileMenuRegression ]; then
        compileSources+=(Paper/PDFTabBarView.swift Paper/ReaderToolbarView.swift Paper/ReaderBackground.swift Paper/PenToolIconView.swift Paper/AnnotationOptionsBarView.swift)
    fi
    if [ "$test" = LaserPointerRegression ]; then compileSources+=(Paper/PDFPresentation.swift); fi
    if [ "$test" = PDFAnnotationSaveRegression ]; then compileSources+=(Paper/ReaderWindowCloseGuard.swift); fi
    if [ "$test" = TextAnnotationHostingRegression ]; then compileSources+=(Paper/AnnotationOptionsBarView.swift Paper/PenToolIconView.swift); fi
    if [ "$test" = PDFRegionToolbarRegression ]; then compileSources+=(Paper/ReaderToolbarView.swift Paper/PenToolIconView.swift); fi
    if [ "$test" = RegionFavoriteRegression ]; then compileSources+=(Paper/RegionFavoriteLibrary.swift Paper/RegionFavoritePreviewController.swift Paper/RegionFavoritesView.swift); fi
    printf '\nRunning %s\n' "$test"
    xcrun swiftc -swift-version 5 -default-isolation MainActor -parse-as-library -module-cache-path "$output/modules" \
        "${compileSources[@]}" "Tests/$test.swift" -o "$output/$test"
    "$output/$test"
done
printf '\nAll requested tests passed. Executables: %s\n' "$output"
