import SwiftUI
import SwiftData
import UniformTypeIdentifiers
#if os(iOS)
import PhotosUI
#endif

struct ScreenshotImportFlow: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allHoldings: [Holding]

    @State private var session: ScreenshotImportSession?
    @State private var showFilePicker = false
    @State private var dropTargeted = false
    @State private var creatingHolding = false
    #if os(iOS)
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var loadingPhotos = false
    #endif

    private var activeHoldings: [Holding] {
        allHoldings.filter { !$0.isDeleted && $0.modelContext != nil && $0.isActive }
    }

    private var saveableCount: Int {
        guard let session else { return 0 }
        return session.holdings.filter { item in
            guard item.include else { return false }
            if session.creationLocked && item.matchedHoldingID == nil { return false }
            if !item.marketValue.isEmpty { return true }
            let matchedQty = item.matchedHoldingID.flatMap { id in activeHoldings.first { $0.id == id }?.quantity }
            return !item.unitNAV.isEmpty && (!item.quantity.isEmpty || matchedQty != nil)
        }.count
    }

    private var closingCount: Int {
        guard let session else { return 0 }
        let updated = session.matchedHoldingIDs
        return session.missing.filter { $0.close && !updated.contains($0.id) }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            ModalBar(
                title: app.portfolioCreationLocked ? tr("Update prices") : tr("Import screenshot"),
                leading: .close
            ) {
                if let session, session.phase == .review {
                    ModalCommitButton(
                        title: saveableCount > 0 ? trf("Save (%d)", saveableCount) : tr("Save"),
                        enabled: saveableCount > 0 || closingCount > 0
                    ) {
                        session.commit(into: context)
                    }
                }
            }

            lockBar
                .padding(.horizontal, reviewMargin)
                .padding(.bottom, 10)

            Group {
                if let session {
                    switch session.phase {
                    case .recognizing:
                        VStack(spacing: 12) {
                            ProgressView()
                            Text(tr("Recognizing text (Simplified Chinese + English)…"))
                                .font(DS.caption)
                                .foregroundStyle(DS.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .review:
                        OCRReviewStage(
                            session: session,
                            activeHoldings: activeHoldings
                        )
                    case .saving:
                        VStack(spacing: 12) {
                            ProgressView()
                            Text(tr("Saving holdings…"))
                                .font(DS.body)
                                .foregroundStyle(DS.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .done:
                        VStack(spacing: 14) {
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 38).monospacedDigit())
                                .foregroundStyle(FlowPalette.income)
                            Text(tr("Saved to Portfolio"))
                                .font(.system(size: 18, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                            Text(session.savedSummary)
                                .font(DS.caption)
                                .foregroundStyle(DS.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button(tr("Done")) { dismiss() }
                                .buttonStyle(AccentButtonStyle())
                                .keyboardShortcut(.defaultAction)
                                .padding(.top, 4)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                    case .failed(let message):
                        EmptyStateView(
                            icon: "exclamationmark.triangle",
                            title: tr("Recognition failed"),
                            subtitle: message
                        ) {
                            HStack(spacing: 10) {
                                Button(tr("Try another image…")) { self.session = nil }
                                    .buttonStyle(GhostButtonStyle())
                                Button(tr("Close")) { dismiss() }
                                    .buttonStyle(AccentButtonStyle())
                            }
                            .padding(.top, 4)
                        }
                        .frame(maxHeight: .infinity)
                    }
                } else {
                    pickStage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #if os(macOS)
        .frame(width: 980, height: 680)
        #endif
        .background(DS.page)
        .sheet(isPresented: $creatingHolding) {
            HoldingEditorSheet(holding: nil)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.png, .jpeg, .tiff, .heic, .image],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                let images = urls.compactMap { url -> PlatformImage? in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return PlatformImage.load(url)
                }
                if !images.isEmpty { start(images) }
            }
        }
        #if os(macOS)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .onPasteCommand(of: [.image, .png, .tiff, .fileURL]) { _ in
            pasteFromClipboard()
        }
        #else
        .onChange(of: photoItems) { _, items in loadPhotos(items) }
        #endif
        .onAppear {
            if !app.pendingOCRImages.isEmpty {
                let images = app.pendingOCRImages
                app.pendingOCRImages = []
                start(images)
            }
        }
    }

    private var lockBar: some View {
        Button {
            Haptics.selection()
            app.portfolioCreationLocked.toggle()
            session?.setCreationLocked(app.portfolioCreationLocked)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: app.portfolioCreationLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(app.portfolioCreationLocked ? DS.accentText : DS.textSecondary)
                Text(app.portfolioCreationLocked
                     ? tr("Locked · Only updates existing holdings")
                     : tr("Unlocked · Screenshots can add new holdings"))
                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(app.portfolioCreationLocked ? tr("Locked") : tr("Unlocked"))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(app.portfolioCreationLocked ? DS.accentText : DS.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(app.portfolioCreationLocked ? DS.accentDark : DS.tile))
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .surfaceCard(radius: DS.radiusInner)
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.99))
    }

    private func start(_ images: [PlatformImage]) {
        let newSession = ScreenshotImportSession(images: images, creationLocked: app.portfolioCreationLocked)
        session = newSession
        let holdings = allHoldings.filter { !$0.isDeleted && $0.modelContext != nil }
        Task { await newSession.run(existingHoldings: holdings) }
    }

    #if os(iOS)
    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        loadingPhotos = true
        Task { @MainActor in
            var images: [PlatformImage] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    images.append(image)
                }
            }
            photoItems = []
            loadingPhotos = false
            if !images.isEmpty { start(images) }
        }
    }
    #endif

    #if os(macOS)
    private func pasteFromClipboard() {
        guard let images = NSPasteboard.general.readObjects(forClasses: [NSImage.self]) as? [NSImage],
              !images.isEmpty else { return }
        start(images)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        var collected: [NSImage] = []
        let group = DispatchGroup()
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    var url: URL?
                    if let direct = item as? URL { url = direct }
                    else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                    if let url, let image = NSImage(contentsOf: url) {
                        collected.append(image)
                    }
                }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                handled = true
                group.enter()
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    defer { group.leave() }
                    if let image = object as? NSImage { collected.append(image) }
                }
            }
        }
        group.notify(queue: .main) {
            if !collected.isEmpty { start(collected) }
        }
        return handled
    }
    #endif

    private var pickStage: some View {
        VStack(spacing: 16) {
            Spacer()
            if app.portfolioCreationLocked && activeHoldings.isEmpty {
                EmptyStateView(
                    icon: "lock.shield",
                    title: tr("No active holdings to update"),
                    subtitle: tr("Creation lock is on. Add your holdings manually first, then import screenshots to update their prices.")
                ) {
                    HStack(spacing: 10) {
                        Button(tr("Add holding")) {
                            Haptics.light()
                            creatingHolding = true
                        }
                        .buttonStyle(AccentButtonStyle())
                        Button(tr("Unlock")) {
                            Haptics.selection()
                            app.portfolioCreationLocked = false
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    .padding(.top, 4)
                }
                .surfaceCard(radius: DS.radiusCard)
                .padding(.horizontal, reviewMargin)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(dropTargeted ? DS.accentText : DS.textSecondary)
                        .frame(width: 68, height: 68)
                        .background(DS.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Text(app.portfolioCreationLocked ? tr("Update holding prices") : tr("Import holdings screenshot"))
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)

                    Text(tr("Supports Alipay Funds, Binance, and brokerage screenshots. Matched holdings update automatically."))
                        .font(DS.caption)
                        .foregroundStyle(DS.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)

                    HStack(spacing: 10) {
                        #if os(macOS)
                        Button(tr("Choose images…")) { showFilePicker = true }
                            .buttonStyle(AccentButtonStyle())
                        Button(tr("Paste from clipboard")) { pasteFromClipboard() }
                            .buttonStyle(GhostButtonStyle())
                        #else
                        if loadingPhotos {
                            ProgressView()
                        } else {
                            PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                                Text(tr("Choose screenshots…"))
                            }
                            .buttonStyle(AccentButtonStyle())
                            Button(tr("Files…")) { showFilePicker = true }
                                .buttonStyle(GhostButtonStyle())
                        }
                        #endif
                    }
                    .padding(.top, 4)
                }
                .padding(28)
                .frame(maxWidth: 460)
                .surfaceCard(radius: DS.radiusCard)
                .padding(.horizontal, reviewMargin)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

#if os(macOS)
private let reviewMargin: CGFloat = 16
#else
private let reviewMargin: CGFloat = DS.phoneMargin
#endif

private struct OCRReviewStage: View {
    @Bindable var session: ScreenshotImportSession
    let activeHoldings: [Holding]

    @State private var showsPreview = false
    @State private var showsIgnored = false
    @State private var pickingDate = false

    private var primaryIndices: [Int] {
        session.holdings.indices.filter { idx in
            !session.creationLocked || session.holdings[idx].matchedHoldingID != nil
        }
    }

    private var ignoredIndices: [Int] {
        guard session.creationLocked else { return [] }
        return session.holdings.indices.filter { session.holdings[$0].matchedHoldingID == nil }
    }

    private var flaggedCount: Int {
        session.holdings.filter { $0.include && !$0.flaggedFields.isEmpty }.count
    }

    private var currentImageBoxes: [CGRect] {
        guard session.showBoxes else { return [] }
        return session.holdings
            .filter { $0.include && $0.imageIndex == session.currentImageIndex }
            .map(\.sourceBox)
    }

    var body: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            if !session.images.isEmpty {
                macScreenshotColumn
                    .padding(14)
                    .frame(width: 400)
                Hairline()
                    .frame(width: 0.5)
            }
            resultsColumn
                .frame(maxWidth: .infinity)
        }
        #else
        resultsColumn
        #endif
    }

    private var macScreenshotColumn: some View {
        VStack(spacing: 8) {
            if !session.images.isEmpty {
                let safeIdx = max(0, min(session.currentImageIndex, session.images.count - 1))
                ScreenshotPane(image: session.images[safeIdx], boxes: currentImageBoxes)
            }
            HStack {
                if session.images.count > 1 {
                    CapsuleSwitch(options: Array(0..<session.images.count),
                                  selection: $session.currentImageIndex) { trf("Image %d", $0 + 1) }
                }
                Spacer()
                PhoneChip(text: tr("Show detections"), symbol: nil, active: session.showBoxes) {
                    session.showBoxes.toggle()
                }
            }
        }
    }

    private var resultsColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        Haptics.light()
                        pickingDate = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "calendar")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("\(tr("Valuation date")) · \(Fmt.compactDate(session.valuationDate))")
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                        }
                        .foregroundStyle(DS.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .surfaceCard(radius: 16)
                    }
                    .buttonStyle(PressOpacityButtonStyle())

                    Spacer()

                    #if os(iOS)
                    if !session.images.isEmpty {
                        PhoneChip(
                            text: showsPreview ? tr("Hide image") : tr("Preview"),
                            symbol: showsPreview ? "chevron.up" : "photo",
                            active: showsPreview
                        ) {
                            withAnimation(.snappy(duration: 0.22)) { showsPreview.toggle() }
                        }
                    }
                    #endif
                }

                #if os(iOS)
                if showsPreview, !session.images.isEmpty {
                    let safeIdx = max(0, min(session.currentImageIndex, session.images.count - 1))
                    VStack(spacing: 8) {
                        ScreenshotPane(image: session.images[safeIdx], boxes: currentImageBoxes)
                            .frame(height: 240)
                        HStack {
                            if session.images.count > 1 {
                                CapsuleSwitch(options: Array(0..<session.images.count),
                                              selection: $session.currentImageIndex, compact: true) {
                                    trf("Image %d", $0 + 1)
                                }
                            }
                            Spacer()
                            PhoneChip(text: tr("Show detections"), symbol: nil, active: session.showBoxes) {
                                session.showBoxes.toggle()
                            }
                        }
                    }
                    .transition(.opacity)
                }
                #endif

                if flaggedCount > 0 {
                    IssueBanner(issue: DataQualityIssue(
                        severity: .warning,
                        icon: "eye.trianglebadge.exclamationmark",
                        message: tr("Low-confidence fields (amber) — verify against the screenshot before saving.")
                    ))
                }

                if !session.accountTotalText.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "sum")
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                        Text(tr("Account total detected:"))
                            .font(DS.caption)
                            .foregroundStyle(DS.textSecondary)
                        Text("\(Fmt.symbol(for: session.accountTotalCurrency))\(session.accountTotalText)")
                            .font(DS.moneySmall)
                            .foregroundStyle(DS.textPrimary)
                        if let checksum = session.checksum {
                            Image(systemName: checksum.matches ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(checksum.matches ? FlowPalette.income : DS.warning)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .surfaceCard(radius: DS.radiusInner)
                }

                if primaryIndices.isEmpty && !ignoredIndices.isEmpty {
                    EmptyStateView(
                        icon: "link.badge.plus",
                        title: tr("No holdings matched automatically"),
                        subtitle: tr("Link a recognized row below to one of your holdings to update its price.")
                    )
                    .surfaceCard(radius: DS.radiusCard)
                }

                ForEach(primaryIndices, id: \.self) { idx in
                    DraftCard(
                        holding: $session.holdings[idx],
                        creationLocked: session.creationLocked,
                        activeHoldings: activeHoldings,
                        onLink: { target in
                            session.linkHolding(session.holdings[idx].id, to: target)
                        }
                    )
                }

                if !ignoredIndices.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            Haptics.selection()
                            withAnimation(.snappy(duration: 0.2)) { showsIgnored.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(DS.textTertiary)
                                Text(trf("Ignored (not in Portfolio) · %d", ignoredIndices.count))
                                    .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(DS.textSecondary)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(DS.textTertiary)
                                    .rotationEffect(.degrees(showsIgnored ? 0 : -90))
                            }
                            .padding(.horizontal, 4)
                            .frame(height: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressOpacityButtonStyle())

                        if showsIgnored || primaryIndices.isEmpty {
                            ForEach(ignoredIndices, id: \.self) { idx in
                                DraftCard(
                                    holding: $session.holdings[idx],
                                    creationLocked: true,
                                    activeHoldings: activeHoldings,
                                    onLink: { target in
                                        session.linkHolding(session.holdings[idx].id, to: target)
                                    }
                                )
                            }
                        }
                    }
                }

                if !session.creationLocked {
                    MissingHoldingsCard(session: session)
                }
            }
            .padding(.horizontal, reviewMargin)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $pickingDate) {
            DateQuickSheet(title: tr("Valuation date"), date: $session.valuationDate, includesTime: false)
                #if os(iOS)
                .presentationDetents([.height(470), .large])
                .presentationDragIndicator(.visible)
                #endif
        }
    }
}

private struct ScreenshotPane: View {
    let image: PlatformImage
    let boxes: [CGRect]

    var body: some View {
        GeometryReader { geo in
            let fitted = fittedRect(imageSize: image.size, in: geo.size)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.18)
                Image(platformImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)
                ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(DS.accent.opacity(0.85), lineWidth: 1.2)
                        .background(RoundedRectangle(cornerRadius: 3).fill(DS.accent.opacity(0.08)))
                        .frame(width: max(4, box.width * fitted.width),
                               height: max(4, box.height * fitted.height))
                        .offset(x: fitted.minX + box.minX * fitted.width,
                                y: fitted.minY + (1 - box.maxY) * fitted.height)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous).strokeBorder(DS.border.opacity(0.6), lineWidth: 0.5))
    }

    private func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (container.width - size.width) / 2,
                      y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
}

private struct MissingHoldingsCard: View {
    @Bindable var session: ScreenshotImportSession

    var body: some View {
        let updated = session.matchedHoldingIDs
        if session.missing.contains(where: { !updated.contains($0.id) }) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Not in this screenshot"))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                Text(tr("Tick the ones you no longer hold. They are marked as sold on the valuation date; their history is kept."))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
                FormCard {
                    ForEach(Array(session.missing.indices), id: \.self) { idx in
                        if !updated.contains(session.missing[idx].id) {
                            Button {
                                Haptics.selection()
                                session.missing[idx].close.toggle()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: session.missing[idx].close ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 18))
                                        .foregroundStyle(session.missing[idx].close ? DS.accentText : DS.textTertiary)
                                    Text(session.missing[idx].label)
                                        .font(.system(size: 14.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(DS.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(session.missing[idx].lastValue)
                                        .font(DS.moneySmall)
                                        .foregroundStyle(DS.textSecondary)
                                }
                                .padding(.horizontal, 14)
                                .frame(minHeight: 46)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(RowPressButtonStyle())
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

private struct DraftCard: View {
    @Binding var holding: ScreenshotImportSession.EditableHolding
    let creationLocked: Bool
    let activeHoldings: [Holding]
    let onLink: (Holding) -> Void

    private enum EditField: String, Identifiable {
        case value, nav, quantity, profit, cost
        var id: String { rawValue }
    }

    @State private var expanded = false
    @State private var activeField: EditField?

    private var isLockedUnmatched: Bool {
        creationLocked && holding.matchedHoldingID == nil
    }

    private func parsed(_ text: String) -> Decimal? {
        AlipayScreenshotParser.extractNumber(text)?.value
    }

    private func format(_ value: Decimal?, scale: Int = 2) -> String {
        guard let value else { return "" }
        return NSDecimalNumber(decimal: value.rounded(scale)).stringValue
    }

    private var displayValueText: String {
        if let mv = parsed(holding.marketValue) {
            return Fmt.money(mv, holding.effectiveCurrencyCode, maskable: false)
        }
        if let nav = parsed(holding.unitNAV) {
            return "\(tr("Unit price")) \(Fmt.money(nav, holding.effectiveCurrencyCode, maskable: false))"
        }
        return tr("Set value")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if !isLockedUnmatched {
                    Button {
                        Haptics.selection()
                        holding.include.toggle()
                    } label: {
                        Image(systemName: holding.include ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(holding.include ? DS.accent : DS.textTertiary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                }

                AssetIcon(name: holding.name, symbol: holding.code, color: DS.accent, size: 34)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(holding.name)
                            .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(1)
                        if !holding.flaggedFields.isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(DS.warning)
                        }
                    }

                    HStack(spacing: 6) {
                        if let matched = holding.matchedLabel {
                            Menu {
                                linkMenuItems
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "link")
                                        .font(.system(size: 10, weight: .semibold))
                                    Text(matched)
                                        .lineLimit(1)
                                }
                                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(FlowPalette.income)
                            }
                            .buttonStyle(.plain)
                        } else if let suggested = holding.suggestedLabel, let sid = holding.suggestedHoldingID,
                                  let target = activeHoldings.first(where: { $0.id == sid }) {
                            Button {
                                Haptics.selection()
                                onLink(target)
                            } label: {
                                TagChip(text: trf("Same as %@?", suggested), color: DS.warning)
                            }
                            .buttonStyle(PressOpacityButtonStyle())
                        } else if !activeHoldings.isEmpty {
                            Menu {
                                linkMenuItems
                            } label: {
                                TagChip(text: tr("Link to holding…"), color: DS.accentText)
                            }
                            .buttonStyle(.plain)
                        } else if !creationLocked {
                            TagChip(text: tr("new"), color: FlowPalette.income)
                        }

                        if let reason = holding.excludedReason {
                            TagChip(text: reason, color: DS.textSecondary)
                        }
                    }
                }

                Spacer(minLength: 6)

                Button {
                    Haptics.light()
                    activeField = .value
                } label: {
                    Text(displayValueText)
                        .font(DS.money(15, weight: .semibold))
                        .foregroundStyle(parsed(holding.marketValue) != nil ? DS.textPrimary : DS.accentText)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(DS.tile)
                        .clipShape(RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                                .strokeBorder(holding.flaggedFields.contains("marketValue") ? DS.warning : .clear, lineWidth: 1)
                        )
                }
                .buttonStyle(PressOpacityButtonStyle())

                Button {
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.18)) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DS.textTertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: 28, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressOpacityButtonStyle())
            }

            if expanded {
                VStack(spacing: 0) {
                    Hairline()
                    detailRow(tr("Value"), value: parsed(holding.marketValue).map { Fmt.money($0, holding.effectiveCurrencyCode, maskable: false) },
                              flagged: holding.flaggedFields.contains("marketValue")) { activeField = .value }
                    Hairline()
                    detailRow(tr("Unit price"), value: parsed(holding.unitNAV).map { Fmt.money($0, holding.effectiveCurrencyCode, maskable: false) },
                              flagged: holding.flaggedFields.contains("unitNAV")) { activeField = .nav }
                    Hairline()
                    detailRow(tr("Quantity"), value: parsed(holding.quantity).map(Fmt.quantity),
                              flagged: holding.flaggedFields.contains("quantity")) { activeField = .quantity }
                    Hairline()
                    detailRow(tr("Unrealized P/L"), value: parsed(holding.profit).map { Fmt.money($0, holding.effectiveCurrencyCode, showSign: true, maskable: false) },
                              flagged: holding.flaggedFields.contains("profit")) { activeField = .profit }
                    Hairline()
                    detailRow(tr("Cost basis"), value: parsed(holding.costBasis).map { Fmt.money($0, holding.effectiveCurrencyCode, maskable: false) },
                              flagged: holding.flaggedFields.contains("costBasis")) { activeField = .cost }
                }
            }
        }
        .padding(14)
        .surfaceCard(radius: DS.radiusCard)
        .opacity(holding.include || isLockedUnmatched ? 1 : 0.5)
        .sheet(item: $activeField) { field in
            switch field {
            case .value:
                AmountPadSheet(
                    title: tr("Value"),
                    subtitle: holding.name,
                    currency: holding.effectiveCurrencyCode,
                    initial: parsed(holding.marketValue),
                    allowsZero: true,
                    allowsEmpty: true
                ) { holding.marketValue = format($0); holding.flaggedFields.remove("marketValue") }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            case .nav:
                AmountPadSheet(
                    title: tr("Unit price"),
                    subtitle: holding.name,
                    currency: holding.effectiveCurrencyCode,
                    maxDecimals: 6,
                    initial: parsed(holding.unitNAV),
                    allowsZero: false,
                    allowsEmpty: true
                ) { holding.unitNAV = format($0, scale: 6); holding.flaggedFields.remove("unitNAV") }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            case .quantity:
                AmountPadSheet(
                    title: tr("Quantity"),
                    subtitle: holding.name,
                    currency: "",
                    plainNumber: true,
                    maxDecimals: 6,
                    initial: parsed(holding.quantity),
                    allowsZero: true,
                    allowsEmpty: true
                ) { holding.quantity = format($0, scale: 6); holding.flaggedFields.remove("quantity") }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            case .profit:
                AmountPadSheet(
                    title: tr("Unrealized P/L"),
                    subtitle: holding.name,
                    currency: holding.effectiveCurrencyCode,
                    initial: parsed(holding.profit),
                    allowsZero: true,
                    allowsNegative: true,
                    allowsEmpty: true
                ) { holding.profit = format($0); holding.flaggedFields.remove("profit") }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            case .cost:
                AmountPadSheet(
                    title: tr("Cost basis"),
                    subtitle: holding.name,
                    currency: holding.effectiveCurrencyCode,
                    initial: parsed(holding.costBasis),
                    allowsZero: true,
                    allowsEmpty: true
                ) { holding.costBasis = format($0); holding.flaggedFields.remove("costBasis") }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            }
        }
    }

    @ViewBuilder
    private var linkMenuItems: some View {
        ForEach(activeHoldings) { target in
            Button {
                Haptics.selection()
                onLink(target)
            } label: {
                let title = ScreenshotImportSession.label(target)
                if holding.matchedHoldingID == target.id {
                    Label(title, systemImage: "checkmark")
                } else {
                    Text(title)
                }
            }
        }
    }

    private func detailRow(_ label: String, value: String?, flagged: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack {
                HStack(spacing: 4) {
                    Text(label)
                        .font(.system(size: 13.5).monospacedDigit())
                        .foregroundStyle(DS.textSecondary)
                    if flagged {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.warning)
                    }
                }
                Spacer()
                Text(value ?? "—")
                    .font(.system(size: 14, weight: value == nil ? .regular : .medium).monospacedDigit())
                    .foregroundStyle(value == nil ? DS.textTertiary : DS.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(DS.textTertiary)
            }
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressButtonStyle())
    }
}
