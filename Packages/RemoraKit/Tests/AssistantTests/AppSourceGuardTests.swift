import Foundation
import Testing

/// Guards on App sources that have no test target of their own: they read the Swift files.
@Suite struct AppSourceGuardTests {
    @Test func transientRecordingInterruptionsDoNotStopTheRoomUntilDeparture() throws {
        let controller = try source("App/Remora/Meetings/MeetingRecordingController.swift")
        let start = try #require(controller.range(of: "    func interrupt("))
        let body = try #require(controller[start.upperBound...].components(separatedBy: "\n    }").first)
        #expect(!body.contains("starts.suppress("))
        #expect(body.contains("starts.retryAfterInterruption("))
        #expect(controller.contains("starts.mayStart(meeting.id)"))
    }

    @Test func aVerifiedRecordingSchedulesItsNextCheckBeforeTheIdleDiscoveryPoll() throws {
        let controller = try source("App/Remora/Meetings/MeetingRecordingController.swift")
        let start = try #require(controller.range(of: "private func renewDeadline("))
        let end = try #require(controller.range(of: "    func stop()", range: start.upperBound..<controller.endIndex))
        let renewal = controller[start.upperBound..<end.lowerBound]
        #expect(renewal.contains(".milliseconds(500)"))
        #expect(renewal.contains("check()"))
        #expect(renewal.contains("interrupt(reason:"))
        #expect(controller.contains("active.audio.seal(through: active.lastVerified)"))
        #expect(controller.contains("active.sealedIntervals.append(active.audio)"))
        #expect(controller.contains("recovery.canResume(meeting, policy: currentPolicy)"))
        #expect(controller.contains("startCapture(active, meeting: meeting)"))
    }

    @Test func meetingLanguageAndSpeechAssetsFollowTheSavedTranscriptionKey() throws {
        let view = try source("App/Remora/Settings/MeetingRecordingSettingsView.swift")
        #expect(view.contains("private var usesOpenAI: Bool { env.dictation.hasTranscriptionKey }"))
        #expect(view.contains("if !usesOpenAI { localSpeechSettings }"))
        #expect(view.contains("guard !usesOpenAI else { return }"))
        #expect(view.contains("OpenAI detects the language"))
        let keyView = try source("App/Remora/Settings/DictationSettingsView.swift")
        #expect(keyView.contains("automatic meeting recording"))
    }

    @Test func meetingLibraryHidesCachedContentUntilItChecksTheCurrentExclusions() throws {
        let view = try source("App/Remora/Meetings/MeetingsWindow.swift")
        #expect(view.contains("loadedSearch == search"))
        let reader = try source("App/Remora/Meetings/MeetingReader.swift")
        #expect(reader.contains("loadedRevision == model.revision"))
        let model = try source("App/Remora/Settings/MeetingSourcesModel.swift")
        #expect(model.contains("guard !Task.isCancelled else { return }"))
    }

    @Test func savedMeetingDetailsDescribeTheRecordingSession() throws {
        let controller = try source("App/Remora/Meetings/MeetingRecordingController.swift")
        #expect(controller.contains("engine: recording.engine"))
        #expect(controller.contains("language: language.rawValue"))
        #expect(controller.contains(".openAI(model: OpenAITranscription.modelID)"))
        #expect(controller.contains("interruptionReason: savedReason"))
        let reader = try source("App/Remora/Meetings/MeetingReader.swift")
        #expect(reader.contains("engineLabel(recording.engine)"))
        #expect(reader.contains("recording.interruptionReason"))
    }

    @Test func meetingUploadsRequireTheOriginalKeyAndCurrentCapturePermission() throws {
        let controller = try source("App/Remora/Meetings/MeetingRecordingController.swift")
        let start = try #require(controller.range(of: "private func mayTranscribe("))
        let gate = controller[start.upperBound...].prefix(while: { $0 != "}" })
        for check in ["owns(recording)", "recording.finishing", "allowed", "env.permissions.accessibilityGranted",
                      "env.permissions.microphone == .granted", "DataGeneration.current",
                      "SnapshotPolicy.current", "TranscriptionKeychain.load()"] {
            #expect(gate.contains(check))
        }
        #expect(controller.contains("active.audio.confirmVerified(through: observationStart"))
        #expect(controller.contains("recording.audio.invalidateUnverifiedAudio()"))
        let env = try source("App/Remora/AppEnvironment.swift")
        #expect(env.contains("meetingRecording.transcriptionKeyChanged()"))
    }

    @Test func meetingMenuShowsSetupOrDetectionStatusBeforeRecordingStarts() throws {
        let menu = try source("App/Remora/MenuBarContent.swift")
        #expect(menu.contains("Set up meeting recording…"))
        #expect(menu.contains("Text(env.meetingRecording.displayStatus)"))
    }

    @Test func windowSwitchesDoNotPresentCaptureStatusPopups() throws {
        let environment = try source("App/Remora/AppEnvironment.swift")
        #expect(!environment.contains("SwitchLabelPanel()"))
    }

    @Test func dictationFailuresUseTheWritingPopoverNotice() throws {
        let controller = try source("App/Remora/Dictation/DictationController.swift")
        #expect(controller.contains("rewrite.showDictationNotice(notice)"))
        #expect(!controller.contains("DictationHUDPanel"))
        let rewrite = try source("App/Remora/Rewrite/RewriteController.swift")
        #expect(rewrite.contains("bar.model.notice = notice.writingNotice"))
    }

    @Test func docsPasteRequiresTheSamePassageAndTargetsOnlyTheActiveSelection() throws {
        let controller = try source("App/Remora/Rewrite/RewriteController.swift")
        let start = try #require(controller.range(of: "private func replaceDocsSelection("))
        let body = try #require(controller[start.upperBound...].components(separatedBy: "\n    }").first)
        let check = try #require(body.range(of: "guard (try? await readDocsSelection(source, field: field)) == original"))
        let paste = try #require(body.range(of: "inserter.insert(replacement, target: .caret"))
        #expect(check.upperBound < paste.lowerBound)
        #expect(body.contains("expectedSelection: field.selection"))
    }

    @Test func writingPopoverOffersLanguageSwitchingOnlyWithMacTranscription() throws {
        let panel = try source("App/Remora/Rewrite/EditBarPanel.swift")
        #expect(panel.contains("if model.mode != .remember, actions?.showsDictationLanguage() == true, let locale = model.recordingLocale"))
        let controller = try source("App/Remora/Rewrite/RewriteController.swift")
        #expect(controller.contains("showsDictationLanguage: { [weak dictation] in dictation?.hasTranscriptionKey == false }"))
    }

    @Test func draftComposesAndInsertPassesTheUntrimmedEditorText() throws {
        let panel = try source("App/Remora/Rewrite/EditBarPanel.swift")
        #expect(panel.contains("actions?.submit(model.instruction, submission)"))
        let controller = try source("App/Remora/Rewrite/RewriteController.swift")
        let compose = try #require(controller.range(of: "case .compose:"))
        let literal = try #require(controller.range(of: "case .insertText:", range: compose.upperBound..<controller.endIndex))
        #expect(controller[literal.upperBound...].contains("insertDraft(draft, context: ctx)"))
        #expect(controller[compose.upperBound..<literal.lowerBound].contains("composeDraft(text, context: ctx)"))
    }

    @Test func insertYieldsFocusBeforeCheckingTheTargetAndOnlyReopensForRetry() throws {
        let controller = try source("App/Remora/Rewrite/RewriteController.swift")
        let start = try #require(controller.range(of: "case .insertText:"))
        let submit = controller[start.upperBound...].components(separatedBy: "\n    }")[0]
        let hide = try #require(submit.range(of: "bar.hideAndReturnFocus()"))
        let task = try #require(submit.range(of: "Task {"))
        #expect(hide.lowerBound < task.lowerBound)

        let insert = try #require(controller.range(of: "private func insertDraft("))
        let body = controller[insert.upperBound...].components(separatedBy: "\n    }")[0]
        #expect(body.contains("gate(field, sample: sample, rules: .denyAll)"))
        let restore = try #require(body.range(of: "bar.restoreAfterPaste()"))
        #expect(body[..<restore.lowerBound].contains("if edit?.generation == mine"))
        #expect(body[..<restore.lowerBound].contains("== context.originalPID"))
        #expect(body.contains("pasteReadyAt: pasteReadyAt"))
        #expect(!body.contains("bar.hideAndReturnFocus()"))
    }

    @Test func hidingTheWritingPanelReleasesInheritedKeyFocusForAnExternalEditor() throws {
        let panel = try source("App/Remora/Rewrite/EditBarPanel.swift")
        let close = try #require(panel.range(of: "func close()"))
        let hide = try #require(panel.range(of: "func hideAndReturnFocus()"))
        let closeBody = panel[close.upperBound...].components(separatedBy: "\n    }")[0]
        #expect(closeBody.contains("hideAndReturnFocus()"))

        let body = panel[hide.upperBound...].components(separatedBy: "\n    }")[0]
        let wasKey = try #require(body.range(of: "let wasKey = panel.isKeyWindow"))
        let orderOut = try #require(body.range(of: "panel.orderOut(nil)", range: wasKey.upperBound..<body.endIndex))
        let release = try #require(body.range(of: "NSApp.deactivate()", range: orderOut.upperBound..<body.endIndex))
        let checks = body[orderOut.upperBound..<release.lowerBound]
        #expect(checks.contains("wasKey") && checks.contains("NSApp.keyWindow != nil"))
        #expect(checks.contains("let front = NSWorkspace.shared.frontmostApplication, front != .current"))
    }

    @Test func rememberingASelectionUsesAnExplicitSaveButton() throws {
        let panel = try source("App/Remora/Rewrite/EditBarPanel.swift")
        let editor = try source("App/Remora/Memory/SavedNoteEditor.swift")
        #expect(panel.contains("if let draft = model.noteDraft"))
        #expect(panel.contains("guard model.canSubmit, let submission = model.mode.submission"))
        #expect(editor.contains("Button(\"Save to memory\", action: save)"))
        #expect(!editor.contains(".keyboardShortcut(.defaultAction)"))
    }

    @Test func blankNotesSaveIndependentlyAndPrefilledNotesKeepTheirSource() throws {
        let controller = try source("App/Remora/Rewrite/RewriteController.swift")
        let preview = try #require(controller.range(of: "private func previewNote()"))
        let save = try #require(controller.range(of: "private func saveNote()"))
        let end = try #require(controller.range(of: "private func noteSourceIsCurrent("))
        let preparing = controller[preview.upperBound..<save.lowerBound]
        #expect(preparing.contains("let blank = SavedNoteDraft(generation: generation)"))
        #expect(preparing.contains("bar.model.noteDraft = blank"))
        #expect(preparing.contains("SavedNoteDraft(text: excerpt, generation: generation, source: source)"))
        let saving = controller[save.upperBound..<end.lowerBound]
        #expect(saving.contains("let source = draft.source"))
        #expect(saving.contains("if let source, !(await noteSourceIsCurrent(source))"))
        #expect(saving.contains("notes.save(text, annotation: annotation, from: source?.context"))
    }

    @Test func chatPanelExplicitlyReceivesMouseEventsAcrossItsTransparentSurface() throws {
        let panel = try source("App/Remora/Chat/ChatPanel.swift")
        #expect(panel.contains("ignoresMouseEvents = false"))
        // Reading false is not sufficient: the setter opts out of alpha-based event routing.
        #expect(!panel.contains("if ignoresMouseEvents"))
    }

    @Test func chatMicrophoneFinishesIntoTheDraftForReview() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        let composer = try #require(view.range(of: "private var composerInput:"))
        #expect(view[composer.upperBound...].contains("model.toggleDictation()"))
        let model = try source("App/Remora/Chat/ChatModel.swift")
        let toggle = try #require(model.range(of: "func toggleDictation()"))
        let body = model[toggle.upperBound...].components(separatedBy: "\n    }")[0]
        #expect(body.contains("appendingTranscript("))
        #expect(!body.contains("send("))
    }

    @Test func chatCanOpenInARegularWindowWhileThePopoverStaysProtected() throws {
        let panel = try source("App/Remora/Chat/ChatPanel.swift")
        #expect(panel.contains("sharingType = .none"))
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains("bar.openChatWindow()"))
        let window = try source("App/Remora/Chat/ChatWindow.swift")
        #expect(window.contains("class ChatWindow: NSWindow,"))
        #expect(!window.contains("sharingType = .none"))
        let controller = try source("App/Remora/Chat/ChatBarController.swift")
        #expect(controller.contains("window.contentView = host"))
        #expect(controller.contains("panel.contentView = host"))
    }

    @Test func chatTranscriptFadesInsideItsPaddingAndKeepsLatestLegible() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains(".padding(.vertical, transcriptEdgeInset)"))
        let mask = try #require(view.range(of: ".mask { transcriptEdgeMask }"))
        #expect(view[mask.upperBound...].contains(".overlay(alignment: .bottomTrailing)"))
    }

    @Test func chatOpensAtTheWelcomeHeadingOrLatestMessage() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains(".defaultScrollAnchor(hasMessages ? .bottom : .top, for: .initialOffset)"))
        #expect(view.contains(".defaultScrollAnchor(.top, for: .alignment)"))
    }

    @Test func storedAndStreamingMessagesOfferAWholeMessageCopyButton() throws {
        let chat = try source("App/Remora/Chat/ChatView.swift")
        let message = try source("App/Remora/Chat/MessageView.swift")
        #expect(chat.contains("CopyMessageButton(text: text)"))
        #expect(chat.contains("CopyMessageButton(text: model.streamingText"))
        #expect(message.contains("CopyMessageButton(text:"))
        #expect(message.contains(".labelStyle(.iconOnly)"))
    }

    @Test func chatMessageBodiesUseNativeSelectableText() throws {
        let chat = try source("App/Remora/Chat/ChatView.swift")
        let markdown = try source("App/Remora/Chat/MarkdownView.swift")
        #expect(chat.contains("SelectableChatText("))
        #expect(markdown.contains("SelectableChatText("))
    }

    @Test func outgoingBubbleCapsSelectableTextAtItsNaturalWidth() throws {
        let chat = try source("App/Remora/Chat/ChatView.swift")
        let bubble = try #require(chat.range(of: "struct UserBubble"))
        let background = try #require(chat[bubble.upperBound...].range(of: ".background("))
        #expect(chat[bubble.upperBound..<background.lowerBound].contains(".frame(maxWidth: ceil(message.content.size().width))"))
    }

    @Test func sendingJumpsToLatestBeforeAnyResponseArrives() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        let send = try #require(view.range(of: ".onChange(of: model.isStreaming, initial: true)"))
        let handler = view[send.upperBound...].prefix(while: { $0 != "}" })
        #expect(handler.contains("if isStreaming { scrollToLatest()"))
        #expect(!view.contains(".onChange(of: model.streamingText)"))
    }

    @Test func chatFollowsLayoutChangesOnlyNearTheLatestMessage() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains(".defaultScrollAnchor(hasMessages && atLatest ? .bottom : nil, for: .sizeChanges)"))
        #expect(view.contains(".onScrollGeometryChange(for: ScrollGeometry.self"))
        #expect(view.contains("if !atLatest && messagePosition.edge == .bottom"))
        #expect(view.contains("if hasMessages && !atLatest && messagePosition.edge != .bottom"))
    }

    @Test func chatHonorsNotificationTargetsOnFirstLayout() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains(".onChange(of: model.scrollTarget, initial: true)"))
    }

    @Test func reopeningAStreamingChatDoesNotReloadItsProvisionalRows() throws {
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains("if !model.isStreaming { model.reload() }"))
    }

    @Test func textSelectionDoesNotInheritBrandTintFromItsContainer() throws {
        let chat = try source("App/Remora/Chat/ChatView.swift")
        let editBar = try source("App/Remora/Rewrite/EditBarPanel.swift")
        let settings = try source("App/Remora/Settings/SettingsView.swift")
        #expect(!chat.contains(".tint(RemoraBrand.accent"))
        #expect(!editBar.contains(".tint(accent)"))
        #expect(!settings.contains(".tint("))
    }

    @Test func confirmationWarningSharesTheBoundedScrollAreaWithTheSummary() throws {
        let card = try source("App/Remora/Chat/ConfirmationCard.swift")
        let warning = try #require(card.range(of: "if proposal.afterUntrustedRead"))
        let cap = try #require(card.range(of: ".frame(maxHeight: summaryMaxHeight)"))
        let allow = try #require(card.range(of: "Button(\"Allow\")"))
        #expect(warning.lowerBound < cap.lowerBound)
        #expect(allow.lowerBound > cap.lowerBound)
    }
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // AssistantTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // RemoraKit
        .deletingLastPathComponent()  // Packages
        .deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// Editing from a hover-opened panel must acquire keyboard focus and use replacement mode.
    @Test func editingTheLatestMessageFocusesTheComposerAndResendsAsAReplacement() throws {
        let message = try source("App/Remora/Chat/MessageView.swift")
        #expect(message.contains("if let id = turn.id, id == model.latestUserTurnID"))
        #expect(message.contains("model.editLastMessage()\n                        bar.open(focusInput: true)"))
        let model = try source("App/Remora/Chat/ChatModel.swift")
        #expect(model.contains("send(text, replacing: editingTurnID)"))
        #expect(model.contains("editingTurnID == nil && !isStreaming && !clearing"))
        let view = try source("App/Remora/Chat/ChatView.swift")
        #expect(view.contains("model.cancelEditing()"))
        #expect(view.contains(".disabled(model.editingTurnID != nil && model.isStreaming)"))
    }

    @Test func notificationSettingsRefreshWhenReturningFromSystemSettings() throws {
        let view = try source("App/Remora/Settings/NotificationsSettingsView.swift")
        #expect(view.contains("NSApplication.didBecomeActiveNotification"))
        #expect(view.components(separatedBy: "await proactive.refreshNotificationAuth()").count == 3)
    }

    @Test func dictationSettingsShowWhereToPasteTheMaskedOpenAIKey() throws {
        let view = try source("App/Remora/Settings/DictationSettingsView.swift")
        let field = try #require(view.range(of: "SecureField(\"OpenAI API key\""))
        let actions = try #require(view.range(of: "Button(dictation.hasTranscriptionKey ? \"Replace key\"", range: field.upperBound..<view.endIndex))
        let input = view[field.lowerBound..<actions.lowerBound]
        #expect(input.contains("prompt: Text("))
        #expect(input.contains(".textFieldStyle(.roundedBorder)"))
    }

    @Test func disconnectDoesNotAskTheUserToLoadRemoraAgain() throws {
        let view = try source("App/Remora/Settings/MCPSettingsView.swift")
        #expect(view.contains("state.changed = connect"))
        #expect(!view.contains("state.changed = true"))
    }

    @Test func messageDetailsShowTheTotalCostBeforeTheIndividualCalls() throws {
        let view = try source("App/Remora/Chat/MessageDetailsView.swift")
        let calls = try #require(view.range(of: "ForEach(Array(calls"))
        #expect(view[..<calls.lowerBound].contains("Total estimated cost"))
        #expect(!view.contains("if calls.count > 1"))
    }

    @Test func chatDetailsReadTheDatabaseOffTheMainActor() throws {
        let model = try source("App/Remora/Chat/ChatModel.swift")
        let details = try #require(model.range(of: "func details(for"))
        let end = try #require(model.range(of: "func requestFocus", range: details.upperBound..<model.endIndex))
        #expect(model[details.lowerBound..<end.lowerBound].contains("Task.detached"))
        let view = try source("App/Remora/Chat/MessageDetailsView.swift")
        #expect(view.contains("await model.details(for: turn)"))
    }

    @Test func closingDictationSettingsStopsPollingBeforeAnotherRefresh() throws {
        let view = try source("App/Remora/Settings/DictationSettingsView.swift")
        #expect(view.contains("do { try await Task.sleep(for: .seconds(1)) } catch { return }"))
    }

    @Test func appearanceControlsStartWithTheSavedBarSettings() throws {
        let view = try source("App/Remora/Settings/AppearanceSettingsView.swift")
        #expect(view.contains("State(initialValue: env.bar.current)"))
        #expect(!view.contains("var bar = BarSettings()"))
    }

    @Test func captureIndicatorsUseRemoraArtworkWithoutAGenericFishFallback() throws {
        let badge = try source("App/Remora/Indicator/WindowBadgePanel.swift")
        let brand = try source("App/Remora/Appearance/RemoraBrand.swift")
        let menuBar = try source("App/Remora/Indicator/MenuBarIcon.swift")
        #expect(badge.contains("RemoraBrand.glyphImage("))
        #expect(menuBar.contains("symbol == RemoraBrand.glyphName"))
        #expect(!badge.contains("\"fish"))
        #expect(!brand.contains("\"fish"))
        #expect(!menuBar.contains("\"fish"))
    }

    @Test func menuBarWaveformTracksRecordingAndHonorsReduceMotion() throws {
        let label = try source("App/Remora/RemoraApp.swift")
        #expect(label.contains("accessibilityReduceMotion"))
        #expect(label.contains("env.meetingRecording.recordingClientName"))
        #expect(label.contains("env.dictation.phase == .listening"))
        let icon = try source("App/Remora/Indicator/MenuBarIcon.swift")
        #expect(icon.contains("NSColor.systemRed"))
        #expect(icon.contains("systemSymbolName: \"waveform\""))
        let controller = try source("App/Remora/Meetings/MeetingRecordingController.swift")
        let ready = try #require(controller.range(of: "active.audio.setMicAllowed(active.observingCall && meeting.micAllowed)"))
        let indicator = try #require(controller.range(of: "recordingClientName = meeting.client.displayName"))
        let update = controller[ready.upperBound..<indicator.lowerBound]
        #expect(update.contains("guard !active.finishing") && update.contains("if active.observingCall"))
        for method in ["private func discardActive()", "func interrupt(reason:", "private func finish(interrupted:"] {
            let body = try #require(controller.range(of: method))
            #expect(controller[body.upperBound...].components(separatedBy: "\n    }")[0].contains("recordingClientName = nil"))
        }
    }

    @Test func captureIndicatorsUseTheBrandAccent() throws {
        let badge = try source("App/Remora/Indicator/WindowBadgePanel.swift")
        let menuBar = try source("App/Remora/Indicator/MenuBarIcon.swift")
        #expect(badge.contains("RemoraBrand.accentColor"))
        #expect(menuBar.contains("RemoraBrand.accentColor"))
        #expect(!badge.contains(".systemOrange"))
        #expect(!menuBar.contains(".systemOrange"))
    }

    @Test func jobRoutingHeaderUsesTheFullRowToToggleItsDisclosure() throws {
        let view = try source("App/Remora/Settings/AccountSettingsView.swift")
        #expect(view.contains("DisclosureGroup(isExpanded: $isJobRoutingExpanded)"))
        let label = try #require(view.range(of: "Text(\"Job routing\")"))
        let modifiers = view[label.upperBound...].prefix(while: { $0 != "}" })
        #expect(modifiers.contains(".frame(maxWidth: .infinity, alignment: .leading)"))
        #expect(modifiers.contains(".contentShape(Rectangle())"))
        #expect(modifiers.contains(".onTapGesture { withAnimation { isJobRoutingExpanded.toggle()"))
    }

    @Test func usagePageScrollsAsAWholeWithAFixedHeightCallTable() throws {
        let view = try source("App/Remora/Settings/UsageSettingsView.swift")
        let body = try #require(view.range(of: "var body: some View {"))
        #expect(view[body.upperBound...].contains("ScrollView {"))
        let table = try source("App/Remora/Settings/Usage/UsageCallTable.swift")
        #expect(table.contains("Table(") && table.contains(".frame(height:"))
    }

    /// The pane reads `llm_calls` through `LLMCallStore` only; GRDB stays in RemoraKit.
    @Test func usagePaneDoesNotImportGRDB() throws {
        let files = try usagePaneSources()
        #expect(files.count >= 6)
        for (name, text) in files { #expect(!text.contains("import GRDB"), "\(name)") }
    }

    /// The daily background budget is gone; the pane must not bring its wording back.
    @Test func usagePaneNeverShowsDailyBudget() throws {
        for (name, text) in try usagePaneSources() {
            #expect(!text.contains("Daily budget") && !text.contains("daily budget"), "\(name)")
            #expect(!text.contains("price table ships empty"), "\(name)")
        }
    }

    /// Unpriced history is repriced off the main actor at launch and when the pane appears.
    @Test func unpricedCallsAreBackfilledOffTheMainActor() throws {
        let env = try source("App/Remora/AppEnvironment.swift")
        #expect(env.contains("UsageRepricer.backfill(store: LLMCallStore(db), prices: prices.table())"))
        let view = try source("App/Remora/Settings/UsageSettingsView.swift")
        let detached = try #require(view.range(of: "Task.detached"))
        #expect(view[detached.upperBound...].contains("UsageRepricer.backfill("))
    }

    private func usagePaneSources() throws -> [(String, String)] {
        let dir = Self.repoRoot.appendingPathComponent("App/Remora/Settings/Usage")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }
        return try [("UsageSettingsView.swift", source("App/Remora/Settings/UsageSettingsView.swift"))]
            + names.sorted().map { ($0, try source("App/Remora/Settings/Usage/\($0)")) }
    }

    /// Peek includes the notch in its window; open does not. Interpolating the window frame
    /// after immediately swapping card offsets briefly puts the header inside the notch.
    @Test func chatOpeningDoesNotAnimateBetweenDifferentWindowCoordinateSpaces() throws {
        let controller = try source("App/Remora/Chat/ChatBarController.swift")
        #expect(!controller.contains("panel.animator().setFrame"))
        #expect(controller.contains(".overlay(alignment: .topLeading)"))
    }

    /// A decorative rewrite animation must respect Reduce Motion and stay an explicit cancel
    /// button; it must not acquire keyboard focus or become a default action.
    @Test func rewriteBadgeRespectsReducedMotionAndKeepsCancellationExplicit() throws {
        let view = try source("App/Remora/Rewrite/CaretIndicatorPanel.swift")
        #expect(view.contains("accessibilityReduceMotion"))
        #expect(view.contains("Button(action: onCancel)"))
        #expect(view.contains("canBecomeKey: Bool { false }"))
        #expect(!view.contains(".keyboardShortcut"))
    }

    @Test func rewriteBadgeShowsAVisibleWritingLabel() throws {
        let view = try source("App/Remora/Rewrite/CaretIndicatorPanel.swift")
        #expect(view.contains("Text(\"Writing…\")"))
        #expect(view.contains("c == .working ? Self.workingSize"))
    }

    /// Return must never approve an action: the card's buttons carry no keyboard shortcut.
    @Test func confirmationCardAllowHasNoKeyboardShortcut() throws {
        let card = try source("App/Remora/Chat/ConfirmationCard.swift")
        #expect(card.contains("Button(\"Allow\")"))
        #expect(!card.contains(".keyboardShortcut"))
        #expect(!card.contains(".defaultAction"))
    }

    /// Settings › Notifications says reminders still notify with proactive messages off.
    @Test func notificationsCaptionSaysRemindersStillNotify() throws {
        let view = try source("App/Remora/Settings/NotificationsSettingsView.swift")
        #expect(view.contains("reminders still notify"))
        #expect(!view.contains("Remora sends nothing on its own"))
    }

    /// Remora logs at `.info`: without `--info` the export is nearly empty. No blocking wait.
    @Test func logExportIncludesInfoAndNeverBlocksAThread() throws {
        let view = try source("App/Remora/Settings/LogsSettingsView.swift")
        #expect(view.contains("\"show\", \"--info\""))
        #expect(!view.contains("DispatchSemaphore"))
    }

    /// Delete-all clears notifications and the chat panel after the wipe.
    @Test func deleteAllClearsWhatIsOnScreen() throws {
        let env = try source("App/Remora/AppEnvironment.swift")
        #expect(env.contains("await proactive.dataDeleted()"))
        let poster = try source("App/Remora/Proactive/SystemNotificationPoster.swift")
        #expect(poster.contains("removeAllDeliveredNotifications()") && poster.contains("removeAllPendingNotificationRequests()"))
    }
}
