import SwiftUI

extension FyreElementRegistry {
    /// Registers all built-in SwiftUI view, text, image, and shape modifiers
    /// included in `FyreSwiftUI`, indexed O(1) by modifier `baseName`.
    func registerBuiltInModifiers() {
        registerBuiltInViewModifiers()
        registerBuiltInTextModifiers()
        registerBuiltInImageModifiers()
        registerBuiltInShapeModifiers()
    }

    private func registerBuiltInViewModifiers() {
        registerViewModifier(AccentColorModifier.self)
        registerViewModifier(AccessibilityActionModifier.self)
        registerViewModifier(AccessibilityActionsModifier.self)
        registerViewModifier(AccessibilityActivationPointModifier.self)
        registerViewModifier(AccessibilityAddTraitsModifier.self)
        registerViewModifier(AccessibilityAdjustableActionModifier.self)
        registerViewModifier(AccessibilityChildrenModifier.self)
        registerViewModifier(AccessibilityCustomContentModifier.self)
        registerViewModifier(AccessibilityDefaultFocusModifier.self)
        registerViewModifier(AccessibilityDirectTouchModifier.self)
        registerViewModifier(AccessibilityDragPointModifier.self)
        registerViewModifier(AccessibilityDropPointModifier.self)
        registerViewModifier(AccessibilityElementModifier.self)
        registerViewModifier(AccessibilityHeadingModifier.self)
        registerViewModifier(AccessibilityHiddenModifier.self)
        registerViewModifier(AccessibilityHintModifier.self)
        registerViewModifier(AccessibilityIdentifierModifier.self)
        registerViewModifier(AccessibilityIgnoresInvertColorsModifier.self)
        registerViewModifier(AccessibilityInputLabelsModifier.self)
        registerViewModifier(AccessibilityLabelModifier.self)
        registerViewModifier(AccessibilityLabeledPairModifier.self)
        registerViewModifier(AccessibilityLinkedGroupModifier.self)
        registerViewModifier(AccessibilityModifier.self)
        registerViewModifier(AccessibilityRemoveTraitsModifier.self)
        registerViewModifier(AccessibilityRepresentationModifier.self)
        registerViewModifier(AccessibilityRespondsToUserInteractionModifier.self)
        registerViewModifier(AccessibilityRotorEntryModifier.self)
        registerViewModifier(AccessibilityRotorModifier.self)
        registerViewModifier(AccessibilityScrollActionModifier.self)
        registerViewModifier(AccessibilityScrollStatusModifier.self)
        registerViewModifier(AccessibilityShowsLargeContentViewerModifier.self)
        registerViewModifier(AccessibilitySortPriorityModifier.self)
        registerViewModifier(AccessibilityTextContentTypeModifier.self)
        registerViewModifier(AccessibilityValueModifier.self)
        registerViewModifier(AccessibilityZoomActionModifier.self)
        registerViewModifier(AlertModifier.self)
        registerViewModifier(AlignmentGuideModifier.self)
        registerViewModifier(AllowedDynamicRangeModifier.self)
        registerViewModifier(AllowsHitTestingModifier.self)
        registerViewModifier(AllowsTighteningModifier.self)
        registerViewModifier(AlternatingRowBackgroundsModifier.self)
        registerViewModifier(AnimationModifier.self)
        registerViewModifier(AspectRatioModifier.self)
        registerViewModifier(AssistiveAccessNavigationIconModifier.self)
        registerViewModifier(AutocorrectionDisabledModifier.self)
        registerViewModifier(BackgroundExtensionEffectModifier.self)
        registerViewModifier(BackgroundModifier.self)
        registerViewModifier(BadgeModifier.self)
        registerViewModifier(BadgeProminenceModifier.self)
        registerViewModifier(BaselineOffsetModifier.self)
        registerViewModifier(BlendModeModifier.self)
        registerViewModifier(BlurModifier.self)
        registerViewModifier(BoldModifier.self)
        registerViewModifier(BorderModifier.self)
        registerViewModifier(BrightnessModifier.self)
        registerViewModifier(ButtonBorderShapeModifier.self)
        registerViewModifier(ButtonRepeatBehaviorModifier.self)
        registerViewModifier(ButtonStyleModifier.self)
        registerViewModifier(ClipShapeModifier.self)
        registerViewModifier(ClippedModifier.self)
        registerViewModifier(ColorEffectModifier.self)
        registerViewModifier(ColorInvertModifier.self)
        registerViewModifier(ColorMultiplyModifier.self)
        registerViewModifier(ColorSchemeModifier.self)
        registerViewModifier(CompositingGroupModifier.self)
        registerViewModifier(ConfirmationDialogModifier.self)
        registerViewModifier(ContainerCornerOffsetModifier.self)
        registerViewModifier(ContainerRelativeFrameModifier.self)
        registerViewModifier(ContainerShapeModifier.self)
        registerViewModifier(ContentShapeModifier.self)
        registerViewModifier(ContentTransitionModifier.self)
        registerViewModifier(ContextMenuModifier.self)
        registerViewModifier(ContrastModifier.self)
        registerViewModifier(ControlGroupStyleModifier.self)
        registerViewModifier(ControlSizeModifier.self)
        registerViewModifier(CornerRadiusModifier.self)
        registerViewModifier(DatePickerStyleModifier.self)
        registerViewModifier(DeleteDisabledModifier.self)
        registerViewModifier(DialogIconModifier.self)
        registerViewModifier(DialogSuppressionToggleModifier.self)
        registerViewModifier(DisableAutocorrectionModifier.self)
        registerViewModifier(DisabledModifier.self)
        registerViewModifier(DisclosureGroupStyleModifier.self)
        registerViewModifier(DistortionEffectModifier.self)
        registerViewModifier(DocumentBrowserContextMenuModifier.self)
        registerViewModifier(DrawingGroupModifier.self)
        registerViewModifier(DynamicTypeSizeModifier.self)
        registerViewModifier(EdgesIgnoringSafeAreaModifier.self)
        registerViewModifier(EnvironmentModifier.self)
        registerViewModifier(EquatableModifier.self)
        registerViewModifier(FileDialogConfirmationLabelModifier.self)
        registerViewModifier(FileDialogCustomizationIDModifier.self)
        registerViewModifier(FileDialogDefaultDirectoryModifier.self)
        registerViewModifier(FileDialogImportsUnresolvedAliasesModifier.self)
        registerViewModifier(FileDialogMessageModifier.self)
        registerViewModifier(FileExporterFilenameLabelModifier.self)
        registerViewModifier(FileExporterModifier.self)
        registerViewModifier(FileImporterModifier.self)
        registerViewModifier(FileMoverModifier.self)
        registerViewModifier(FixedSizeModifier.self)
        registerViewModifier(FlipsForRightToLeftLayoutDirectionModifier.self)
        registerViewModifier(FocusableModifier.self)
        registerViewModifier(FocusedModifier.self)
        registerViewModifier(FontDesignModifier.self)
        registerViewModifier(FontModifier.self)
        registerViewModifier(FontWeightModifier.self)
        registerViewModifier(FontWidthModifier.self)
        registerViewModifier(ForegroundColorModifier.self)
        registerViewModifier(ForegroundStyleModifier.self)
        registerViewModifier(FormStyleModifier.self)
        registerViewModifier(FrameModifier.self)
        registerViewModifier(FullScreenCoverModifier.self)
        registerViewModifier(GaugeStyleModifier.self)
        registerViewModifier(GeometryGroupModifier.self)
        registerViewModifier(GestureModifier.self)
        registerViewModifier(GlassEffectModifier.self)
        registerViewModifier(GlassEffectTransitionModifier.self)
        registerViewModifier(GrayscaleModifier.self)
        registerViewModifier(GridCellAnchorModifier.self)
        registerViewModifier(GridCellColumnsModifier.self)
        registerViewModifier(GridCellUnsizedAxesModifier.self)
        registerViewModifier(GridColumnAlignmentModifier.self)
        registerViewModifier(GroupBoxStyleModifier.self)
        registerViewModifier(HeaderProminenceModifier.self)
        registerViewModifier(HelpModifier.self)
        registerViewModifier(HiddenModifier.self)
        registerViewModifier(HighPriorityGestureModifier.self)
        registerViewModifier(HueRotationModifier.self)
        registerViewModifier(IdModifier.self)
        registerViewModifier(IgnoresSafeAreaModifier.self)
        registerViewModifier(ImageScaleModifier.self)
        registerViewModifier(InspectorColumnWidthModifier.self)
        registerViewModifier(InteractiveDismissDisabledModifier.self)
        registerViewModifier(InvalidatableContentModifier.self)
        registerViewModifier(ItalicModifier.self)
        registerViewModifier(KerningModifier.self)
        registerViewModifier(LabelIconToTitleSpacingModifier.self)
        registerViewModifier(LabelReservedIconWidthModifier.self)
        registerViewModifier(LabelStyleModifier.self)
        registerViewModifier(LabeledContentStyleModifier.self)
        registerViewModifier(LabelsHiddenModifier.self)
        registerViewModifier(LabelsVisibilityModifier.self)
        registerViewModifier(LayerEffectModifier.self)
        registerViewModifier(LayoutDirectionBehaviorModifier.self)
        registerViewModifier(LayoutPriorityModifier.self)
        registerViewModifier(LineLimitModifier.self)
        registerViewModifier(LineSpacingModifier.self)
        registerViewModifier(ListItemTintModifier.self)
        registerViewModifier(ListRowBackgroundModifier.self)
        registerViewModifier(ListRowInsetsModifier.self)
        registerViewModifier(ListRowSeparatorModifier.self)
        registerViewModifier(ListRowSeparatorTintModifier.self)
        registerViewModifier(ListRowSpacingModifier.self)
        registerViewModifier(ListSectionSeparatorModifier.self)
        registerViewModifier(ListSectionSeparatorTintModifier.self)
        registerViewModifier(ListSectionSpacingModifier.self)
        registerViewModifier(ListStyleModifier.self)
        registerViewModifier(LuminanceToAlphaModifier.self)
        registerViewModifier(MaskModifier.self)
        registerViewModifier(MatchedGeometryEffectModifier.self)
        registerViewModifier(MaterialActiveAppearanceModifier.self)
        registerViewModifier(MenuActionDismissBehaviorModifier.self)
        registerViewModifier(MenuIndicatorModifier.self)
        registerViewModifier(MenuStyleModifier.self)
        registerViewModifier(MinimumScaleFactorModifier.self)
        registerViewModifier(MonospacedDigitModifier.self)
        registerViewModifier(MonospacedModifier.self)
        registerViewModifier(MoveDisabledModifier.self)
        registerViewModifier(MultilineTextAlignmentModifier.self)
        registerViewModifier(NavigationBarBackButtonHiddenModifier.self)
        registerViewModifier(NavigationBarHiddenModifier.self)
        registerViewModifier(NavigationBarItemsModifier.self)
        registerViewModifier(NavigationBarTitleModifier.self)
        registerViewModifier(NavigationDestinationModifier.self)
        registerViewModifier(NavigationDocumentModifier.self)
        registerViewModifier(NavigationLinkIndicatorVisibilityModifier.self)
        registerViewModifier(NavigationSplitViewColumnWidthModifier.self)
        registerViewModifier(NavigationSplitViewStyleModifier.self)
        registerViewModifier(NavigationSubtitleModifier.self)
        registerViewModifier(NavigationTitleModifier.self)
        registerViewModifier(NavigationTransitionModifier.self)
        registerViewModifier(NavigationViewStyleModifier.self)
        registerViewModifier(OffsetModifier.self)
        registerViewModifier(OnAppearModifier.self)
        registerViewModifier(OnChangeModifier.self)
        registerViewModifier(OnContinueUserActivityModifier.self)
        registerViewModifier(OnDeleteModifier.self)
        registerViewModifier(OnDisappearModifier.self)
        registerViewModifier(OnGeometryChangeModifier.self)
        registerViewModifier(OnHoverModifier.self)
        registerViewModifier(OnInsertModifier.self)
        registerViewModifier(OnMoveModifier.self)
        registerViewModifier(OnOpenURLModifier.self)
        registerViewModifier(OnPencilDoubleTapModifier.self)
        registerViewModifier(OnPencilSqueezeModifier.self)
        registerViewModifier(OnReceiveModifier.self)
        registerViewModifier(OnSubmitModifier.self)
        registerViewModifier(OnTapGestureModifier.self)
        registerViewModifier(OpacityModifier.self)
        registerViewModifier(OverlayModifier.self)
        registerViewModifier(PaddingModifier.self)
        registerViewModifier(PaletteSelectionEffectModifier.self)
        registerViewModifier(PickerStyleModifier.self)
        registerViewModifier(PopoverModifier.self)
        registerViewModifier(PositionModifier.self)
        registerViewModifier(PreferredColorSchemeModifier.self)
        registerViewModifier(PresentationBackgroundInteractionModifier.self)
        registerViewModifier(PresentationBackgroundModifier.self)
        registerViewModifier(PresentationCompactAdaptationModifier.self)
        registerViewModifier(PresentationContentInteractionModifier.self)
        registerViewModifier(PresentationCornerRadiusModifier.self)
        registerViewModifier(PresentationDragIndicatorModifier.self)
        registerViewModifier(PresentationSizingModifier.self)
        registerViewModifier(PrivacySensitiveModifier.self)
        registerViewModifier(ProgressViewStyleModifier.self)
        registerViewModifier(ProjectionEffectModifier.self)
        registerViewModifier(RedactedModifier.self)
        registerViewModifier(RefreshableModifier.self)
        registerViewModifier(Rotation3DEffectModifier.self)
        registerViewModifier(RotationEffectModifier.self)
        registerViewModifier(SafeAreaBarModifier.self)
        registerViewModifier(SafeAreaInsetModifier.self)
        registerViewModifier(SaturationModifier.self)
        registerViewModifier(ScaleEffectModifier.self)
        registerViewModifier(ScaledToFillModifier.self)
        registerViewModifier(ScaledToFitModifier.self)
        registerViewModifier(ScenePaddingModifier.self)
        registerViewModifier(ScrollContentBackgroundModifier.self)
        registerViewModifier(ScrollDisabledModifier.self)
        registerViewModifier(ScrollDismissesKeyboardModifier.self)
        registerViewModifier(ScrollEdgeEffectHiddenModifier.self)
        registerViewModifier(ScrollEdgeEffectStyleModifier.self)
        registerViewModifier(ScrollIndicatorsFlashModifier.self)
        registerViewModifier(ScrollInputBehaviorModifier.self)
        registerViewModifier(SearchCompletionModifier.self)
        registerViewModifier(SearchModifier.self)
        registerViewModifier(SearchPresentationToolbarBehaviorModifier.self)
        registerViewModifier(SearchToolbarBehaviorModifier.self)
        registerViewModifier(SearchableModifier.self)
        registerViewModifier(SectionActionsModifier.self)
        registerViewModifier(SectionIndexLabelModifier.self)
        registerViewModifier(SelectionDisabledModifier.self)
        registerViewModifier(ShadowModifier.self)
        registerViewModifier(SheetModifier.self)
        registerViewModifier(SimultaneousGestureModifier.self)
        registerViewModifier(SliderThumbVisibilityModifier.self)
        registerViewModifier(SpeechAdjustedPitchModifier.self)
        registerViewModifier(SpeechAlwaysIncludesPunctuationModifier.self)
        registerViewModifier(SpeechAnnouncementsQueuedModifier.self)
        registerViewModifier(SpeechSpellsOutCharactersModifier.self)
        registerViewModifier(StrikethroughModifier.self)
        registerViewModifier(SubmitLabelModifier.self)
        registerViewModifier(SubmitScopeModifier.self)
        registerViewModifier(SwipeActionsModifier.self)
        registerViewModifier(SymbolEffectsRemovedModifier.self)
        registerViewModifier(SymbolRenderingModeModifier.self)
        registerViewModifier(SymbolVariantModifier.self)
        registerViewModifier(TabItemModifier.self)
        registerViewModifier(TabViewSearchActivationModifier.self)
        registerViewModifier(TabViewSidebarBottomBarModifier.self)
        registerViewModifier(TabViewSidebarFooterModifier.self)
        registerViewModifier(TabViewSidebarHeaderModifier.self)
        registerViewModifier(TabViewStyleModifier.self)
        registerViewModifier(TableColumnHeadersModifier.self)
        registerViewModifier(TagModifier.self)
        registerViewModifier(TaskModifier.self)
        registerViewModifier(TextCaseModifier.self)
        registerViewModifier(TextEditorStyleModifier.self)
        registerViewModifier(TextFieldStyleModifier.self)
        registerViewModifier(TextScaleModifier.self)
        registerViewModifier(TextSelectionAffinityModifier.self)
        registerViewModifier(TextSelectionModifier.self)
        registerViewModifier(TintModifier.self)
        registerViewModifier(ToggleStyleModifier.self)
        registerViewModifier(ToolbarBackgroundModifier.self)
        registerViewModifier(ToolbarBackgroundVisibilityModifier.self)
        registerViewModifier(ToolbarColorSchemeModifier.self)
        registerViewModifier(ToolbarForegroundStyleModifier.self)
        registerViewModifier(ToolbarModifier.self)
        registerViewModifier(ToolbarRoleModifier.self)
        registerViewModifier(ToolbarTitleDisplayModeModifier.self)
        registerViewModifier(ToolbarTitleMenuModifier.self)
        registerViewModifier(ToolbarVisibilityModifier.self)
        registerViewModifier(TrackingModifier.self)
        registerViewModifier(TransformEffectModifier.self)
        registerViewModifier(TransitionModifier.self)
        registerViewModifier(TruncationModeModifier.self)
        registerViewModifier(TypeSelectEquivalentModifier.self)
        registerViewModifier(TypesettingLanguageModifier.self)
        registerViewModifier(UnderlineModifier.self)
        registerViewModifier(UnredactedModifier.self)
        registerViewModifier(UserActivityModifier.self)
        registerViewModifier(WritingDirectionModifier.self)
        registerViewModifier(WritingToolsAffordanceVisibilityModifier.self)
        registerViewModifier(WritingToolsBehaviorModifier.self)
        registerViewModifier(ZIndexModifier.self)

        if #available(iOS 15.0, macOS 12.0, tvOS 15.0, watchOS 8.0, *) {
            registerViewModifier(AccessibilityChartDescriptorModifier.self)
        }

        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            registerViewModifier(ScrollIndicatorsModifier.self)
            registerViewModifier(SearchSuggestionsModifier.self)
        }

        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, visionOS 1.0, *) {
            registerViewModifier(PresentationDetentsModifier.self)
        }

        if #available(iOS 17.0, macOS 14.0, *) {
            registerViewModifier(InspectorModifier.self)
        }

        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            registerViewModifier(ScrollTargetBehaviorModifier.self)
            registerViewModifier(ScrollTransitionModifier.self)
            registerViewModifier(SensoryFeedbackModifier.self)
            registerViewModifier(SymbolEffectModifier.self)
            registerViewModifier(VisualEffectModifier.self)
        }

        if #available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, *) {
            registerViewModifier(DefaultAdaptableTabBarPlacementModifier.self)
        }

        if #available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *) {
            registerViewModifier(MatchedTransitionSourceModifier.self)
            registerViewModifier(OnScrollGeometryChangeModifier.self)
            registerViewModifier(OnScrollTargetVisibilityChangeModifier.self)
            registerViewModifier(TabViewCustomizationModifier.self)
        }

        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *) {
            registerViewModifier(OnInteractiveResizeChangeModifier.self)
        }

        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
            registerViewModifier(ButtonSizingModifier.self)
            registerViewModifier(SymbolColorRenderingModeModifier.self)
            registerViewModifier(SymbolVariableValueModeModifier.self)
            registerViewModifier(TabBarMinimizeBehaviorModifier.self)
        }

        #if !os(tvOS)
        registerViewModifier(OnLongPressGestureModifier.self)
        #endif

        #if os(iOS)
        registerViewModifier(DefersSystemGesturesModifier.self)
        registerViewModifier(StatusBarHiddenModifier.self)
        registerViewModifier(TabViewBottomAccessoryModifier.self)
        #endif

        #if os(iOS) || os(macOS)
        registerViewModifier(DraggableModifier.self)
        registerViewModifier(DropDestinationModifier.self)
        registerViewModifier(KeyboardShortcutModifier.self)
        registerViewModifier(OnDropModifier.self)
        #endif

        #if os(iOS) || os(macOS)
        if #available(iOS 16.0, macOS 26.0, *) {
            registerViewModifier(FindDisabledModifier.self)
            registerViewModifier(FindNavigatorModifier.self)
            registerViewModifier(ReplaceDisabledModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS)
        if #available(iOS 17.0, macOS 14.0, *) {
            registerViewModifier(OnKeyPressModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS)
        registerViewModifier(SearchScopesModifier.self)
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(visionOS)
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, visionOS 1.0, *) {
            registerViewModifier(OnContinuousHoverModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        registerViewModifier(GlassEffectIDModifier.self)
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            registerViewModifier(BackgroundStyleModifier.self)
            registerViewModifier(InteractionActivityTrackingTagModifier.self)
            registerViewModifier(MenuOrderModifier.self)
            registerViewModifier(PersistentSystemOverlaysModifier.self)
            registerViewModifier(RenameActionModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        if #available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *) {
            registerViewModifier(ScrollBounceBehaviorModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        if #available(iOS 17.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            registerViewModifier(DefaultFocusModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            registerViewModifier(ContentMarginsModifier.self)
            registerViewModifier(CoordinateSpaceModifier.self)
            registerViewModifier(DefaultScrollAnchorModifier.self)
            registerViewModifier(FocusEffectDisabledModifier.self)
            registerViewModifier(SafeAreaPaddingModifier.self)
            registerViewModifier(ScrollClipDisabledModifier.self)
            registerViewModifier(ScrollPositionModifier.self)
            registerViewModifier(ScrollTargetLayoutModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
            registerViewModifier(ContentToolbarModifier.self)
            registerViewModifier(GlassEffectUnionModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
        if #available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *) {
            registerViewModifier(OnScrollPhaseChangeModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(visionOS)
        if #available(iOS 16.0, macOS 12.0, visionOS 1.0, *) {
            registerViewModifier(TableStyleModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(visionOS)
        if #available(iOS 18.0, macOS 15.0, visionOS 2.0, *) {
            registerViewModifier(SearchFocusedModifier.self)
        }
        #endif

        #if os(iOS) || os(macOS) || os(visionOS)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            registerViewModifier(SearchSelectionModifier.self)
        }
        #endif

        #if os(iOS) || os(tvOS)
        registerViewModifier(KeyboardTypeModifier.self)
        registerViewModifier(TextContentTypeModifier.self)
        #endif

        #if os(iOS) || os(tvOS) || os(macOS) || os(watchOS)
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            registerViewModifier(ContainerBackgroundModifier.self)
        }
        #endif

        #if os(iOS) || os(tvOS) || os(visionOS)
        registerViewModifier(AutocapitalizationModifier.self)
        registerViewModifier(HoverEffectDisabledModifier.self)
        registerViewModifier(TextInputAutocapitalizationModifier.self)
        #endif

        #if os(iOS) || os(tvOS) || os(visionOS)
        if #available(iOS 13.4, tvOS 16.0, *) {
            registerViewModifier(DefaultHoverEffectModifier.self)
            registerViewModifier(HoverEffectModifier.self)
        }
        #endif

        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        registerViewModifier(ActionSheetModifier.self)
        registerViewModifier(IndexViewStyleModifier.self)
        registerViewModifier(NavigationBarTitleDisplayModeModifier.self)
        #endif

        #if os(iOS) || os(visionOS)
        registerViewModifier(ListSectionMarginsModifier.self)
        registerViewModifier(StatusBarModifier.self)
        #endif

        #if os(iOS) || os(visionOS) || os(watchOS)
        if #available(iOS 26.0, visionOS 26.0, watchOS 26.0, *) {
            registerViewModifier(ListSectionIndexVisibilityModifier.self)
        }
        #endif

        #if os(macOS)
        registerViewModifier(AllowsWindowActivationEventsModifier.self)
        registerViewModifier(DialogPreventsAppTerminationModifier.self)
        registerViewModifier(DialogSeverityModifier.self)
        registerViewModifier(DismissalConfirmationDialogModifier.self)
        registerViewModifier(FileDialogBrowserOptionsModifier.self)
        registerViewModifier(HandlesExternalEventsModifier.self)
        registerViewModifier(HorizontalRadioGroupLayoutModifier.self)
        registerViewModifier(MenuButtonStyleModifier.self)
        registerViewModifier(ModifierKeyAlternateModifier.self)
        registerViewModifier(OnCommandModifier.self)
        registerViewModifier(OnDeleteCommandModifier.self)
        registerViewModifier(PresentationPreventsAppTerminationModifier.self)
        registerViewModifier(PresentedWindowToolbarStyleModifier.self)
        registerViewModifier(SpringLoadingBehaviorModifier.self)
        registerViewModifier(TextInputCompletionModifier.self)
        registerViewModifier(TextInputSuggestionsModifier.self)
        registerViewModifier(TouchBarCustomizationLabelModifier.self)
        registerViewModifier(TouchBarItemPresenceModifier.self)
        registerViewModifier(TouchBarItemPrincipalModifier.self)
        registerViewModifier(WindowDismissBehaviorModifier.self)
        registerViewModifier(WindowFullScreenBehaviorModifier.self)
        registerViewModifier(WindowMinimizeBehaviorModifier.self)
        registerViewModifier(WindowResizeBehaviorModifier.self)
        registerViewModifier(WindowToolbarFullScreenVisibilityModifier.self)
        #endif

        #if os(macOS)
        if #available(macOS 13.0, *) {
            registerViewModifier(CopyableModifier.self)
            registerViewModifier(CuttableModifier.self)
            registerViewModifier(ImportableFromServicesModifier.self)
            registerViewModifier(PasteDestinationModifier.self)
        }
        #endif

        #if os(macOS)
        if #available(macOS 14.0, *) {
            registerViewModifier(FileDialogURLEnabledModifier.self)
            registerViewModifier(ToolbarItemHiddenModifier.self)
        }
        #endif

        #if os(macOS)
        if #available(macOS 26.0, *) {
            registerViewModifier(WindowResizeAnchorModifier.self)
        }
        #endif

        #if os(macOS) || os(tvOS)
        registerViewModifier(FocusSectionModifier.self)
        registerViewModifier(OnExitCommandModifier.self)
        #endif

        #if os(macOS) || os(tvOS) || os(visionOS)
        registerViewModifier(PointerVisibilityModifier.self)
        #endif

        #if os(macOS) || os(tvOS) || os(watchOS)
        registerViewModifier(FocusScopeModifier.self)
        registerViewModifier(PrefersDefaultFocusModifier.self)
        #endif

        #if os(macOS) || os(visionOS)
        if #available(macOS 13.0, visionOS 1.0, *) {
            registerViewModifier(PresentedWindowStyleModifier.self)
        }
        #endif

        #if os(tvOS)
        registerViewModifier(OnPlayPauseCommandModifier.self)
        #endif

        #if os(tvOS) || os(visionOS)
        if #available(tvOS 17.0, visionOS 1.0, *) {
            registerViewModifier(ListRowHoverEffectDisabledModifier.self)
            registerViewModifier(ListRowHoverEffectModifier.self)
        }
        #endif

        #if os(visionOS)
        registerViewModifier(HandGestureShortcutModifier.self)
        registerViewModifier(ImmersiveEnvironmentPickerModifier.self)
        registerViewModifier(OrnamentModifier.self)
        #endif

        #if os(visionOS)
        if #available(visionOS 2.0, *) {
            registerViewModifier(OnVolumeViewpointChangeModifier.self)
            registerViewModifier(SupportedVolumeViewpointsModifier.self)
        }
        #endif

        #if os(visionOS)
        if #available(visionOS 26.0, *) {
            registerViewModifier(ContentCaptureProtectedModifier.self)
            registerViewModifier(OnWorldRecenterModifier.self)
        }
        #endif

        #if os(watchOS)
        registerViewModifier(AccessibilityQuickActionModifier.self)
        registerViewModifier(DefaultWheelPickerItemHeightModifier.self)
        registerViewModifier(DigitalCrownAccessoryModifier.self)
        registerViewModifier(DigitalCrownRotationModifier.self)
        registerViewModifier(ListRowPlatterColorModifier.self)
        #endif
    }

    private func registerBuiltInTextModifiers() {
        registerTextModifier(BaselineOffsetModifier.self)
        registerTextModifier(BoldModifier.self)
        registerTextModifier(FontModifier.self)
        registerTextModifier(ForegroundStyleModifier.self)
        registerTextModifier(ItalicModifier.self)
        registerTextModifier(KerningModifier.self)
        registerTextModifier(MonospacedDigitModifier.self)
        registerTextModifier(MonospacedModifier.self)
        registerTextModifier(StrikethroughModifier.self)
        registerTextModifier(TrackingModifier.self)
        registerTextModifier(UnderlineModifier.self)
    }

    private func registerBuiltInImageModifiers() {
        registerImageModifier(ResizableModifier.self)
    }

    private func registerBuiltInShapeModifiers() {
        registerShapeModifier(FillModifier.self)
        registerShapeModifier(IntersectionShapeModifier.self)
        registerShapeModifier(LineIntersectionShapeModifier.self)
        registerShapeModifier(LineSubtractionShapeModifier.self)
        registerShapeModifier(OffsetShapeModifier.self)
        registerShapeModifier(RotationShapeModifier.self)
        registerShapeModifier(ScaleShapeModifier.self)
        registerShapeModifier(SizeShapeModifier.self)
        registerShapeModifier(StrokeBorderModifier.self)
        registerShapeModifier(StrokeModifier.self)
        registerShapeModifier(SubtractingShapeModifier.self)
        registerShapeModifier(SymmetricDifferenceShapeModifier.self)
        registerShapeModifier(TransformShapeModifier.self)
        registerShapeModifier(TrimModifier.self)
        registerShapeModifier(UnionShapeModifier.self)
    }
}
