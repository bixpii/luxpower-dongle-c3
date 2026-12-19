import Cocoa
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var statusBadgeBox: NSView!
    private var statusDot: NSView!
    private var statusBadge: NSTextField!
    private var portPopup: NSPopUpButton!
    private var baudPopup: NSPopUpButton!
    private var fwSourceSegment: NSSegmentedControl!
    private var autoBootCheck: NSButton!
    private var fwField: NSTextField!
    private var fwMetaLabel: NSTextField!
    private var backupField: NSTextField!
    private var progressBar: NSProgressIndicator!
    private var statusLabel: NSTextField!
    private var logView: NSTextView!

    private var solutionCard: NSView!
    private var solutionIcon: NSImageView!
    private var solutionTitle: NSTextField!
    private var solutionBody: NSTextField!

    private var btnBackup: NSButton!
    private var btnFlash: NSButton!
    private var btnBoth: NSButton!
    private var btnRestore: NSButton!
    private var btnRefresh: NSButton!
    private var btnBrowseFw: NSButton!
    private var btnBrowseBk: NSButton!

    private var isBusy = false
    private var isProbing = false
    private var isBootDetected = false
    private var lastDetectedPort = ""
    private var probeProcess: Process?
    private let probeLock = NSLock()
    private var autoDetectTimer: Timer?
    private let defaults = UserDefaults.standard
    private let defaultFw = "/Users/bixpii/Documents/LUXPOWER/Firmware/Firmware-yan-esphome/yan-lux-dongle-firmware.factory.bin"
    private let githubFwURL = "https://raw.githubusercontent.com/bixpii/luxpower-dongle-c3/main/firmware/yan-lux-dongle-firmware.factory.bin"
    private let defaultBk = "/Users/bixpii/Documents/LUXPOWER/Backup"
    private var localFwPath = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        buildUI()
        refreshPorts()
        updateFwMeta()
        setSolution(
            kind: .info,
            title: "Mẹo nhanh: Đưa Dongle vào Boot Mode",
            body: "1) Rút USB-TTL  →  2) Nối chân HDMI 12 với GND (HDMI 16 hoặc 17)  →  3) Cắm USB-TTL vào máy tính, đợi 2 giây rồi ngắt dây HDMI 12 khỏi GND (đèn không sáng là thành công)."
        )
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if CommandLine.arguments.contains("--dump-layout") {
            if CommandLine.arguments.contains("--github") {
                fwSourceSegment.selectedSegment = 1
                onFwSourceChanged()
            }
            window.layoutIfNeeded()
            for v in window.contentView?.subviews ?? [] {
                print("SUBVIEW:", String(describing: type(of: v)), v.frame)
                for sv in v.subviews {
                    print("  CHILD:", String(describing: type(of: sv)), sv.frame)
                }
            }
            NSApp.terminate(nil)
        }

        startAutoDetectTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        autoDetectTimer?.invalidate()
        cancelProbe()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func setupMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Thoát LuxPower Dongle Flasher", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        NSApp.mainMenu = mainMenu
    }

    private func makeCard(bg: NSColor? = nil, border: NSColor? = nil, radius: CGFloat = 10) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = radius
        v.layer?.borderWidth = 0.75
        v.layer?.backgroundColor = (bg ?? NSColor.controlBackgroundColor).cgColor
        v.layer?.borderColor = (border ?? NSColor.separatorColor.withAlphaComponent(0.55)).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    private func makeLabel(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: size, weight: weight)
        lbl.textColor = color
        lbl.translatesAutoresizingMaskIntoConstraints = false
        return lbl
    }

    private func makeActionButton(_ title: String, symbol: String, action: Selector, primary: Bool = false) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = .large
        btn.font = NSFont.systemFont(ofSize: 12.5, weight: primary ? .semibold : .medium)
        if #available(macOS 11.0, *), let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            btn.image = img
            btn.imagePosition = .imageLeading
        }
        if primary {
            btn.keyEquivalent = "\r"
            btn.bezelColor = .controlAccentColor
        }
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: 38).isActive = true
        return btn
    }

    private func configureSingleLineField(_ field: NSTextField) {
        field.lineBreakMode = .byTruncatingMiddle
        field.maximumNumberOfLines = 1
        field.cell?.usesSingleLineMode = true
        field.cell?.lineBreakMode = .byTruncatingMiddle
        field.cell?.isScrollable = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.translatesAutoresizingMaskIntoConstraints = false
    }

    private func buildUI() {
        let rect = NSRect(x: 0, y: 0, width: 860, height: 760)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "LuxPower Dongle Flasher"
        window.minSize = NSSize(width: 780, height: 690)
        window.center()
        window.delegate = self

        let content = NSView(frame: rect)
        content.autoresizingMask = [.width, .height]
        window.contentView = content

        // 1. Header Bar
        let iconBox = NSView()
        iconBox.wantsLayer = true
        iconBox.layer?.cornerRadius = 10
        iconBox.layer?.masksToBounds = true
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(iconBox)

        let iconView = NSImageView()
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let appImg = Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage {
            iconView.image = appImg
        } else if #available(macOS 11.0, *), let img = NSImage(systemSymbolName: "cpu.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
            iconView.image = img.withSymbolConfiguration(cfg)
            iconView.contentTintColor = .controlAccentColor
        }
        iconBox.addSubview(iconView)

        let titleLabel = makeLabel("LuxPower Dongle Flasher", size: 18, weight: .bold)
        let subLabel = makeLabel("Công cụ Backup và Flash Custom Firmware ESPHOME cho Luxpower Dongle E", size: 12, weight: .regular, color: .secondaryLabelColor)
        content.addSubview(titleLabel)
        content.addSubview(subLabel)

        statusBadgeBox = makeCard(
            bg: NSColor.systemBlue.withAlphaComponent(0.12),
            border: NSColor.systemBlue.withAlphaComponent(0.35),
            radius: 13
        )
        content.addSubview(statusBadgeBox)

        statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3.5
        statusDot.layer?.backgroundColor = NSColor.systemBlue.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusBadgeBox.addSubview(statusDot)

        statusBadge = NSTextField(labelWithString: "Sẵn sàng")
        statusBadge.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        statusBadge.alignment = .left
        statusBadge.textColor = .systemBlue
        statusBadge.translatesAutoresizingMaskIntoConstraints = false
        statusBadgeBox.addSubview(statusBadge)

        // 2. Settings Card
        let settingsHeader = makeLabel("CẤU HÌNH KẾT NỐI & FIRMWARE", size: 11, weight: .semibold, color: .secondaryLabelColor)
        content.addSubview(settingsHeader)

        let settingsCard = makeCard(radius: 12)
        content.addSubview(settingsCard)

        let lblPort = makeLabel("Cổng USB-TTL:", size: 13, weight: .medium)
        portPopup = NSPopUpButton()
        portPopup.target = self
        portPopup.action = #selector(onPortChanged)
        portPopup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        portPopup.translatesAutoresizingMaskIntoConstraints = false

        btnRefresh = NSButton(title: "Làm mới", target: self, action: #selector(onRefreshPorts))
        btnRefresh.bezelStyle = .rounded
        btnRefresh.translatesAutoresizingMaskIntoConstraints = false

        let lblBaud = makeLabel("Tốc độ:", size: 13, weight: .medium)
        baudPopup = NSPopUpButton()
        baudPopup.addItems(withTitles: ["115200", "230400", "460800", "921600"])
        baudPopup.selectItem(withTitle: defaults.string(forKey: "baud") ?? "115200")
        baudPopup.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let lblFwSrc = makeLabel("Nguồn Firmware:", size: 13, weight: .medium)
        fwSourceSegment = NSSegmentedControl(
            labels: ["File trên máy", "GitHub (tự tải mới nhất)"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(onFwSourceChanged)
        )
        fwSourceSegment.segmentStyle = .rounded
        fwSourceSegment.selectedSegment = defaults.integer(forKey: "fw_source")
        fwSourceSegment.translatesAutoresizingMaskIntoConstraints = false

        let autoBootSaved = defaults.object(forKey: "auto_boot") as? Bool ?? true
        autoBootCheck = NSButton(checkboxWithTitle: "Tự nhận Boot Mode", target: self, action: #selector(onAutoBootToggled))
        autoBootCheck.state = autoBootSaved ? .on : .off
        autoBootCheck.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        autoBootCheck.translatesAutoresizingMaskIntoConstraints = false

        let lblFw = makeLabel("File / URL Firmware:", size: 13, weight: .medium)
        let savedFw = defaults.string(forKey: "fw_path")
        localFwPath = savedFw ?? (FileManager.default.fileExists(atPath: defaultFw) ? defaultFw : "")
        fwField = NSTextField(string: localFwPath)
        fwField.placeholderString = "Chọn file *.factory.bin để nạp..."
        configureSingleLineField(fwField)

        btnBrowseFw = NSButton(title: "Chọn file...", target: self, action: #selector(onBrowseFw))
        btnBrowseFw.bezelStyle = .rounded
        btnBrowseFw.translatesAutoresizingMaskIntoConstraints = false

        fwMetaLabel = makeLabel("", size: 11.5, weight: .regular, color: .secondaryLabelColor)
        fwMetaLabel.lineBreakMode = .byTruncatingMiddle
        fwMetaLabel.maximumNumberOfLines = 1
        fwMetaLabel.cell?.usesSingleLineMode = true
        fwMetaLabel.cell?.lineBreakMode = .byTruncatingMiddle
        fwMetaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let lblBk = makeLabel("Thư mục Backup:", size: 13, weight: .medium)
        let initBk = defaults.string(forKey: "backup_dir") ?? defaultBk
        backupField = NSTextField(string: initBk)
        backupField.placeholderString = "Chọn thư mục lưu file backup gốc (4 MB)..."
        configureSingleLineField(backupField)

        btnBrowseBk = NSButton(title: "Chọn thư mục...", target: self, action: #selector(onBrowseBackup))
        btnBrowseBk.bezelStyle = .rounded
        btnBrowseBk.translatesAutoresizingMaskIntoConstraints = false

        for v in [lblPort, portPopup!, btnRefresh!, lblBaud, baudPopup!, divider, lblFwSrc, fwSourceSegment!, autoBootCheck!, lblFw, fwField!, btnBrowseFw!, fwMetaLabel!, lblBk, backupField!, btnBrowseBk!] {
            settingsCard.addSubview(v)
        }

        // 3. Action Buttons (4 main actions, clean & spacious)
        btnBackup = makeActionButton("Backup Gốc (4 MB)", symbol: "arrow.down.doc.fill", action: #selector(onBackup))
        btnFlash = makeActionButton("Nạp Firmware Mới", symbol: "bolt.fill", action: #selector(onFlash), primary: true)
        btnBoth = makeActionButton("Backup + Nạp Tự Động", symbol: "arrow.triangle.2.circlepath", action: #selector(onBackupAndFlash))
        btnRestore = makeActionButton("Khôi phục Gốc", symbol: "arrow.uturn.backward.circle.fill", action: #selector(onRestore))

        let btnStack = NSStackView(views: [btnBackup, btnFlash, btnBoth, btnRestore])
        btnStack.orientation = .horizontal
        btnStack.distribution = .fillEqually
        btnStack.spacing = 10
        btnStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(btnStack)

        // 4. Progress Bar + Status
        progressBar = NSProgressIndicator()
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 100
        progressBar.doubleValue = 0
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(progressBar)

        statusLabel = makeLabel("Sẵn sàng", size: 12, weight: .semibold, color: .secondaryLabelColor)
        statusLabel.alignment = .right
        content.addSubview(statusLabel)

        // 5. Modern Terminal Console Card
        let consoleCard = makeCard(
            bg: NSColor(calibratedRed: 0.07, green: 0.10, blue: 0.17, alpha: 1.0),
            border: NSColor.white.withAlphaComponent(0.10),
            radius: 12
        )
        content.addSubview(consoleCard)

        let consoleTopBar = NSView()
        consoleTopBar.wantsLayer = true
        consoleTopBar.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.04).cgColor
        consoleTopBar.translatesAutoresizingMaskIntoConstraints = false
        consoleCard.addSubview(consoleTopBar)

        let logHeader = makeLabel("ESPTOOL CONSOLE", size: 11, weight: .semibold, color: NSColor(calibratedWhite: 0.68, alpha: 1.0))
        consoleTopBar.addSubview(logHeader)

        let btnOpenBk = NSButton(title: "Mở thư mục Backup", target: self, action: #selector(onOpenBackupDir))
        btnOpenBk.bezelStyle = .rounded
        btnOpenBk.controlSize = .small
        btnOpenBk.translatesAutoresizingMaskIntoConstraints = false
        consoleTopBar.addSubview(btnOpenBk)

        let btnCopyLog = NSButton(title: "Copy Log", target: self, action: #selector(onCopyLog))
        btnCopyLog.bezelStyle = .rounded
        btnCopyLog.controlSize = .small
        btnCopyLog.translatesAutoresizingMaskIntoConstraints = false
        consoleTopBar.addSubview(btnCopyLog)

        let btnClearLog = NSButton(title: "Xóa Log", target: self, action: #selector(onClearLog))
        btnClearLog.bezelStyle = .rounded
        btnClearLog.controlSize = .small
        btnClearLog.translatesAutoresizingMaskIntoConstraints = false
        consoleTopBar.addSubview(btnClearLog)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        consoleCard.addSubview(scrollView)

        logView = NSTextView(frame: NSRect(x: 0, y: 0, width: 780, height: 220))
        logView.minSize = NSSize(width: 0, height: 0)
        logView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        logView.isVerticallyResizable = true
        logView.isHorizontallyResizable = false
        logView.autoresizingMask = [.width]
        logView.textContainer?.widthTracksTextView = true
        logView.textContainer?.containerSize = NSSize(width: 780, height: CGFloat.greatestFiniteMagnitude)
        logView.textContainerInset = NSSize(width: 8, height: 8)
        logView.isEditable = false
        logView.isSelectable = true
        logView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        logView.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.16, alpha: 1.0)
        logView.textColor = NSColor(calibratedRed: 0.89, green: 0.91, blue: 0.94, alpha: 1.0)
        scrollView.documentView = logView

        // 6. Solution / Troubleshooting Card (below log)
        solutionCard = makeCard(radius: 12)
        content.addSubview(solutionCard)

        solutionIcon = NSImageView()
        solutionIcon.translatesAutoresizingMaskIntoConstraints = false
        solutionTitle = makeLabel("Giải pháp & Hướng dẫn", size: 13, weight: .bold)
        solutionBody = makeLabel("", size: 12, weight: .regular, color: .labelColor)
        solutionBody.lineBreakMode = .byWordWrapping
        solutionBody.maximumNumberOfLines = 6
        solutionBody.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        solutionCard.addSubview(solutionIcon)
        solutionCard.addSubview(solutionTitle)
        solutionCard.addSubview(solutionBody)

        // 7. Brand Footer
        let footerLeft = makeLabel("© 2027 Yan - IoT  •  All Rights Reserved", size: 11, weight: .medium, color: .secondaryLabelColor)
        let footerRight = makeLabel("Hỗ trợ: 0393.656.939  •  bixpii@gmail.com", size: 11, weight: .regular, color: .secondaryLabelColor)
        content.addSubview(footerLeft)
        content.addSubview(footerRight)

        // Auto Layout Constraints
        NSLayoutConstraint.activate([
            iconBox.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            iconBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            iconBox.widthAnchor.constraint(equalToConstant: 42),
            iconBox.heightAnchor.constraint(equalToConstant: 42),

            iconView.topAnchor.constraint(equalTo: iconBox.topAnchor),
            iconView.leadingAnchor.constraint(equalTo: iconBox.leadingAnchor),
            iconView.trailingAnchor.constraint(equalTo: iconBox.trailingAnchor),
            iconView.bottomAnchor.constraint(equalTo: iconBox.bottomAnchor),

            titleLabel.topAnchor.constraint(equalTo: iconBox.topAnchor, constant: 1),
            titleLabel.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 12),

            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),

            statusBadgeBox.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            statusBadgeBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            statusBadgeBox.heightAnchor.constraint(equalToConstant: 26),

            statusDot.centerYAnchor.constraint(equalTo: statusBadgeBox.centerYAnchor),
            statusDot.leadingAnchor.constraint(equalTo: statusBadgeBox.leadingAnchor, constant: 11),
            statusDot.widthAnchor.constraint(equalToConstant: 7),
            statusDot.heightAnchor.constraint(equalToConstant: 7),

            statusBadge.centerYAnchor.constraint(equalTo: statusBadgeBox.centerYAnchor),
            statusBadge.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 7),
            statusBadge.trailingAnchor.constraint(equalTo: statusBadgeBox.trailingAnchor, constant: -12),

            settingsHeader.topAnchor.constraint(equalTo: iconBox.bottomAnchor, constant: 14),
            settingsHeader.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),

            settingsCard.topAnchor.constraint(equalTo: settingsHeader.bottomAnchor, constant: 6),
            settingsCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            settingsCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            lblPort.topAnchor.constraint(equalTo: settingsCard.topAnchor, constant: 14),
            lblPort.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor, constant: 16),
            lblPort.widthAnchor.constraint(equalToConstant: 140),

            portPopup.centerYAnchor.constraint(equalTo: lblPort.centerYAnchor),
            portPopup.leadingAnchor.constraint(equalTo: lblPort.trailingAnchor, constant: 8),

            btnRefresh.centerYAnchor.constraint(equalTo: lblPort.centerYAnchor),
            btnRefresh.leadingAnchor.constraint(equalTo: portPopup.trailingAnchor, constant: 8),
            btnRefresh.widthAnchor.constraint(equalToConstant: 88),

            lblBaud.centerYAnchor.constraint(equalTo: lblPort.centerYAnchor),
            lblBaud.leadingAnchor.constraint(equalTo: btnRefresh.trailingAnchor, constant: 14),

            baudPopup.centerYAnchor.constraint(equalTo: lblPort.centerYAnchor),
            baudPopup.leadingAnchor.constraint(equalTo: lblBaud.trailingAnchor, constant: 6),
            baudPopup.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -16),
            baudPopup.widthAnchor.constraint(equalToConstant: 96),

            divider.topAnchor.constraint(equalTo: lblPort.bottomAnchor, constant: 12),
            divider.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor, constant: 16),
            divider.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -16),

            lblFwSrc.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 12),
            lblFwSrc.leadingAnchor.constraint(equalTo: lblPort.leadingAnchor),
            lblFwSrc.widthAnchor.constraint(equalToConstant: 140),

            fwSourceSegment.centerYAnchor.constraint(equalTo: lblFwSrc.centerYAnchor),
            fwSourceSegment.leadingAnchor.constraint(equalTo: lblFwSrc.trailingAnchor, constant: 8),

            autoBootCheck.centerYAnchor.constraint(equalTo: lblFwSrc.centerYAnchor),
            autoBootCheck.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -16),

            lblFw.topAnchor.constraint(equalTo: lblFwSrc.bottomAnchor, constant: 14),
            lblFw.leadingAnchor.constraint(equalTo: lblPort.leadingAnchor),
            lblFw.widthAnchor.constraint(equalToConstant: 140),

            fwField.centerYAnchor.constraint(equalTo: lblFw.centerYAnchor),
            fwField.leadingAnchor.constraint(equalTo: lblFw.trailingAnchor, constant: 8),

            btnBrowseFw.centerYAnchor.constraint(equalTo: lblFw.centerYAnchor),
            btnBrowseFw.leadingAnchor.constraint(equalTo: fwField.trailingAnchor, constant: 8),
            btnBrowseFw.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -16),
            btnBrowseFw.widthAnchor.constraint(equalToConstant: 120),

            fwMetaLabel.topAnchor.constraint(equalTo: fwField.bottomAnchor, constant: 5),
            fwMetaLabel.leadingAnchor.constraint(equalTo: fwField.leadingAnchor),
            fwMetaLabel.trailingAnchor.constraint(equalTo: btnBrowseFw.trailingAnchor),

            lblBk.topAnchor.constraint(equalTo: fwMetaLabel.bottomAnchor, constant: 12),
            lblBk.leadingAnchor.constraint(equalTo: lblPort.leadingAnchor),
            lblBk.widthAnchor.constraint(equalToConstant: 140),
            lblBk.bottomAnchor.constraint(equalTo: settingsCard.bottomAnchor, constant: -16),

            backupField.centerYAnchor.constraint(equalTo: lblBk.centerYAnchor),
            backupField.leadingAnchor.constraint(equalTo: lblBk.trailingAnchor, constant: 8),

            btnBrowseBk.centerYAnchor.constraint(equalTo: lblBk.centerYAnchor),
            btnBrowseBk.leadingAnchor.constraint(equalTo: backupField.trailingAnchor, constant: 8),
            btnBrowseBk.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -16),
            btnBrowseBk.widthAnchor.constraint(equalToConstant: 120),

            btnStack.topAnchor.constraint(equalTo: settingsCard.bottomAnchor, constant: 14),
            btnStack.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor),
            btnStack.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor),

            progressBar.topAnchor.constraint(equalTo: btnStack.bottomAnchor, constant: 12),
            progressBar.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: statusLabel.leadingAnchor, constant: -12),

            statusLabel.centerYAnchor.constraint(equalTo: progressBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor),
            statusLabel.widthAnchor.constraint(equalToConstant: 210),

            consoleCard.topAnchor.constraint(equalTo: progressBar.bottomAnchor, constant: 12),
            consoleCard.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor),
            consoleCard.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor),
            consoleCard.bottomAnchor.constraint(equalTo: solutionCard.topAnchor, constant: -12),
            consoleCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),

            consoleTopBar.topAnchor.constraint(equalTo: consoleCard.topAnchor),
            consoleTopBar.leadingAnchor.constraint(equalTo: consoleCard.leadingAnchor),
            consoleTopBar.trailingAnchor.constraint(equalTo: consoleCard.trailingAnchor),
            consoleTopBar.heightAnchor.constraint(equalToConstant: 34),

            logHeader.centerYAnchor.constraint(equalTo: consoleTopBar.centerYAnchor),
            logHeader.leadingAnchor.constraint(equalTo: consoleTopBar.leadingAnchor, constant: 14),

            btnClearLog.centerYAnchor.constraint(equalTo: consoleTopBar.centerYAnchor),
            btnClearLog.trailingAnchor.constraint(equalTo: consoleTopBar.trailingAnchor, constant: -10),

            btnCopyLog.centerYAnchor.constraint(equalTo: consoleTopBar.centerYAnchor),
            btnCopyLog.trailingAnchor.constraint(equalTo: btnClearLog.leadingAnchor, constant: -6),

            btnOpenBk.centerYAnchor.constraint(equalTo: consoleTopBar.centerYAnchor),
            btnOpenBk.trailingAnchor.constraint(equalTo: btnCopyLog.leadingAnchor, constant: -6),

            scrollView.topAnchor.constraint(equalTo: consoleTopBar.bottomAnchor, constant: 2),
            scrollView.leadingAnchor.constraint(equalTo: consoleCard.leadingAnchor, constant: 4),
            scrollView.trailingAnchor.constraint(equalTo: consoleCard.trailingAnchor, constant: -4),
            scrollView.bottomAnchor.constraint(equalTo: consoleCard.bottomAnchor, constant: -4),

            solutionCard.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor),
            solutionCard.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor),
            solutionCard.bottomAnchor.constraint(equalTo: footerLeft.topAnchor, constant: -10),

            footerLeft.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor, constant: 2),
            footerLeft.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),

            footerRight.centerYAnchor.constraint(equalTo: footerLeft.centerYAnchor),
            footerRight.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -2),

            solutionIcon.topAnchor.constraint(equalTo: solutionCard.topAnchor, constant: 11),
            solutionIcon.leadingAnchor.constraint(equalTo: solutionCard.leadingAnchor, constant: 14),
            solutionIcon.widthAnchor.constraint(equalToConstant: 16),
            solutionIcon.heightAnchor.constraint(equalToConstant: 16),

            solutionTitle.centerYAnchor.constraint(equalTo: solutionIcon.centerYAnchor),
            solutionTitle.leadingAnchor.constraint(equalTo: solutionIcon.trailingAnchor, constant: 7),
            solutionTitle.trailingAnchor.constraint(equalTo: solutionCard.trailingAnchor, constant: -14),

            solutionBody.topAnchor.constraint(equalTo: solutionTitle.bottomAnchor, constant: 5),
            solutionBody.leadingAnchor.constraint(equalTo: solutionIcon.leadingAnchor),
            solutionBody.trailingAnchor.constraint(equalTo: solutionTitle.trailingAnchor),
            solutionBody.bottomAnchor.constraint(equalTo: solutionCard.bottomAnchor, constant: -11),
        ])

        appendLog("Sẵn sàng. Chọn cổng USB-TTL, file Firmware và thư mục Backup rồi bấm thao tác.\n")
    }

    private enum BannerKind {
        case info, running, success, error
    }

    private func setBadge(_ text: String, kind: BannerKind) {
        DispatchQueue.main.async {
            self.statusBadge.stringValue = text
            let color: NSColor
            switch kind {
            case .info: color = .systemBlue
            case .running: color = .systemOrange
            case .success: color = .systemGreen
            case .error: color = .systemRed
            }
            self.statusBadge.textColor = color
            self.statusDot.layer?.backgroundColor = color.cgColor
            self.statusBadgeBox.layer?.backgroundColor = color.withAlphaComponent(0.12).cgColor
            self.statusBadgeBox.layer?.borderColor = color.withAlphaComponent(0.35).cgColor
        }
    }

    private func setSolution(kind: BannerKind, title: String, body: String) {
        DispatchQueue.main.async {
            let accent: NSColor
            let symbolName: String
            switch kind {
            case .info:
                accent = .systemBlue
                symbolName = "info.circle.fill"
            case .running:
                accent = .systemOrange
                symbolName = "gearshape.2.fill"
            case .success:
                accent = .systemGreen
                symbolName = "checkmark.circle.fill"
            case .error:
                accent = .systemRed
                symbolName = "exclamationmark.triangle.fill"
            }
            if #available(macOS 11.0, *), let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                self.solutionIcon.image = img.withSymbolConfiguration(cfg)
                self.solutionIcon.contentTintColor = accent
            }
            self.solutionCard.layer?.backgroundColor = accent.withAlphaComponent(0.08).cgColor
            self.solutionCard.layer?.borderColor = accent.withAlphaComponent(0.45).cgColor
            self.solutionTitle.textColor = accent
            self.solutionTitle.stringValue = title
            self.solutionBody.stringValue = body
        }
    }

    private func diagnoseAndShowSolution(output: String, context: String) {
        let low = output.lowercased()
        if (low.contains("invalid head of packet") || low.contains("serial noise or corruption"))
            && (low.contains("stub running") || low.contains("changing baud rate") || low.contains("configuring flash size")) {
            setBadge("Lỗi tốc độ / nhiễu", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Giảm Tốc độ xuống 230400 hoặc 115200 (\(context))",
                body: """
                • Nguyên nhân: Tốc độ Baud đang chọn quá cao gây nhiễu dây HDMI/USB-TTL (hay gặp khi Backup 4 MB ở 460800, trong khi Nạp vẫn chạy được 460800).
                • Bước 1: Chuyển mục "Tốc độ" xuống 115200 (ổn định nhất) hoặc 230400.
                • Bước 2: Rút cáp USB-TTL ra và đưa lại vào Boot Mode (để reset tốc độ trên chip), sau đó bấm chạy lại.
                """
            )
        } else if low.contains("no serial data received") || low.contains("failed to connect") || low.contains("wrong boot mode") || low.contains("invalid head of packet") {
            setBadge("Lỗi Boot Mode", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Chưa vào được chế độ Boot Mode (\(context))",
                body: """
                • Bước 1: Rút cáp USB-TTL khỏi máy tính để ngắt nguồn dongle.
                • Bước 2: Dùng dây nối chân HDMI 12 xuống GND (chân HDMI 16 hoặc 17).
                • Bước 3: Cắm lại USB-TTL vào máy tính, ĐỢI ĐÚNG 2 GIÂY rồi ngắt dây HDMI 12 khỏi GND (đèn LED trên dongle không sáng là đã vào Boot mode).
                • Bước 4: Bấm thử lại nút vừa chọn (nếu vẫn không nhận, thử đảo ngược 2 dây TX ↔ RX).
                """
            )
        } else if low.contains("could not open") || low.contains("resource busy") || low.contains("permission denied") || low.contains("no such file") {
            setBadge("Lỗi cổng USB", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Không mở được cổng USB-TTL",
                body: """
                • Đóng các phần mềm khác đang chiếm cổng (ESPHome Web trên Chrome, Arduino, screen...).
                • Bấm nút "Làm mới" để chọn lại đúng cổng /dev/cu.usb* (hoặc rút USB-TTL cắm sang cổng khác).
                """
            )
        } else if low.contains("timed out") || low.contains("stopped") || low.contains("hash") || low.contains("md5") || low.contains("slip") {
            setBadge("Lỗi truyền dữ liệu", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Lỗi tốc độ / nhiễu đường truyền USB-TTL",
                body: """
                • Hạ mục "Tốc độ" từ 460800 (hoặc 921600) xuống 115200 rồi chạy lại.
                • Kiểm tra lại các chân cắm trên mạch chuyển HDMI đảm bảo tiếp xúc chắc, không lỏng dây GND/TX/RX.
                """
            )
        } else if low.contains("no module named esptool") {
            setBadge("Thiếu esptool", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Máy chưa cài thư viện esptool",
                body: "Mở ứng dụng Terminal và chạy lệnh:  /usr/bin/python3 -m pip install esptool"
            )
        } else {
            setBadge("Thất bại", kind: .error)
            setSolution(
                kind: .error,
                title: "Có lỗi khi \(context)",
                body: "Kiểm tra lại dòng lỗi ở khung Nhật ký phía trên, đảm bảo dongle đang ở Boot mode (đèn tắt) và đúng cổng USB-TTL."
            )
        }
    }

    private var isGitHubSource: Bool {
        fwSourceSegment?.selectedSegment == 1
    }

    @objc private func onFwSourceChanged() {
        if !isGitHubSource {
            // Đang chuyển về File trên máy: khôi phục đường dẫn local đã lưu
            fwField.stringValue = localFwPath
        }
        updateFwMeta()
        savePrefs()
    }

    private func updateFwMeta() {
        if isGitHubSource {
            fwField.stringValue = githubFwURL
            fwField.isEditable = false
            fwField.textColor = .secondaryLabelColor
            btnBrowseFw.title = "Mở GitHub"
            btnBrowseFw.isEnabled = !isBusy
            fwMetaLabel.stringValue = "✓ Tự động tải bản firmware/yan-lux-dongle-firmware.factory.bin từ GitHub • Nạp tại 0x0"
            fwMetaLabel.textColor = .systemBlue
            return
        }

        fwField.isEditable = true
        fwField.textColor = .labelColor
        btnBrowseFw.title = "Chọn file..."
        btnBrowseFw.isEnabled = !isBusy
        let fw = fwField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        localFwPath = fw
        guard !fw.isEmpty else {
            fwMetaLabel.stringValue = "Chưa chọn file firmware."
            fwMetaLabel.textColor = .secondaryLabelColor
            return
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fw),
              let sz = attrs[.size] as? Int64 else {
            fwMetaLabel.stringValue = "Không tìm thấy file tại đường dẫn này."
            fwMetaLabel.textColor = .systemRed
            return
        }
        let mb = String(format: "%.2f MB", Double(sz) / 1048576.0)
        if fw.contains(".ota.") {
            fwMetaLabel.stringValue = "⚠ \(mb) — Đây là file .ota.bin (chỉ dùng cho OTA, nạp mới qua USB phải chọn *.factory.bin!)"
            fwMetaLabel.textColor = .systemOrange
        } else {
            fwMetaLabel.stringValue = "✓ Sẵn sàng (\(mb)) • Nạp ở offset 0x0"
            fwMetaLabel.textColor = .systemGreen
        }
    }

    private func savePrefs() {
        defaults.set(fwSourceSegment.selectedSegment, forKey: "fw_source")
        defaults.set(autoBootCheck.state == .on, forKey: "auto_boot")
        if !isGitHubSource {
            localFwPath = fwField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(localFwPath, forKey: "fw_path")
        }
        defaults.set(backupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "backup_dir")
        defaults.set(baudPopup.titleOfSelectedItem ?? "460800", forKey: "baud")
    }

    @objc private func onPortChanged() {
        isBootDetected = false
        lastDetectedPort = ""
        setBadge("Sẵn sàng", kind: .info)
    }

    @objc private func onAutoBootToggled() {
        savePrefs()
        if autoBootCheck.state != .on {
            cancelProbe()
        } else {
            isBootDetected = false
            onAutoDetectTick()
        }
    }

    @objc private func onRefreshPorts() {
        refreshPorts()
    }

    private func listUsbPorts() -> [String] {
        let devItems = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        var ports = devItems.filter { $0.hasPrefix("cu.usb") }.sorted().map { "/dev/\($0)" }
        if ports.isEmpty {
            ports = devItems.filter { $0.hasPrefix("tty.usb") }.sorted().map { "/dev/\($0)" }
        }
        return ports
    }

    private func refreshPorts() {
        let prev = portPopup.titleOfSelectedItem
        let ports = listUsbPorts()
        let curItems = portPopup.itemTitles
        if ports.isEmpty {
            if curItems != ["(Chưa thấy cổng USB-TTL)"] {
                portPopup.removeAllItems()
                portPopup.addItem(withTitle: "(Chưa thấy cổng USB-TTL)")
                isBootDetected = false
                lastDetectedPort = ""
                if !isBusy {
                    setBadge("Chưa thấy cổng", kind: .info)
                    setStatus(0, "Chưa thấy USB-TTL")
                }
            }
            return
        }

        if curItems != ports {
            let added = ports.first(where: { !curItems.contains($0) })
            portPopup.removeAllItems()
            portPopup.addItems(withTitles: ports)
            if let added = added {
                portPopup.selectItem(withTitle: added)
                isBootDetected = false
                lastDetectedPort = ""
                appendLog("\n==> Phát hiện cổng USB-TTL mới: \(added)\n")
            } else if let prev = prev, ports.contains(prev) {
                portPopup.selectItem(withTitle: prev)
            } else {
                isBootDetected = false
                lastDetectedPort = ""
            }
        }
    }

    private func startAutoDetectTimer() {
        autoDetectTimer?.invalidate()
        autoDetectTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.onAutoDetectTick()
        }
    }

    private func cancelProbe() {
        probeLock.lock()
        let proc = probeProcess
        probeLock.unlock()
        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
    }

    private func cancelProbeAndWait() {
        cancelProbe()
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            probeLock.lock()
            let probing = isProbing
            probeLock.unlock()
            if !probing { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    private func onAutoDetectTick() {
        refreshPorts()
        guard !isBusy, autoBootCheck.state == .on else { return }
        let port = portPopup.titleOfSelectedItem ?? ""
        guard !port.isEmpty, !port.hasPrefix("(") else { return }
        if isBootDetected && lastDetectedPort == port { return }

        probeLock.lock()
        if isProbing {
            probeLock.unlock()
            return
        }
        isProbing = true
        probeLock.unlock()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            defer {
                self.probeLock.lock()
                self.isProbing = false
                self.probeProcess = nil
                self.probeLock.unlock()
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [
                "-m", "esptool",
                "--chip", "esp32c3",
                "--before", "no_reset",
                "--no-stub",
                "--after", "no_reset",
                "--connect-attempts", "1",
                "--port", port,
                "--baud", "115200",
                "chip_id"
            ]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            self.probeLock.lock()
            self.probeProcess = proc
            self.probeLock.unlock()

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                return
            }

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let out = String(data: data, encoding: .utf8) ?? ""
            guard proc.terminationStatus == 0, !self.isBusy else { return }

            let info = self.extractChipInfo(out)
            DispatchQueue.main.async {
                guard !self.isBusy, self.portPopup.titleOfSelectedItem == port else { return }
                self.isBootDetected = true
                self.lastDetectedPort = port
                self.setStatus(0, "\(info.chip) • \(info.macFull)")
                self.setBadge("\(info.chip) • \(info.macFull)", kind: .success)
                self.setSolution(
                    kind: .success,
                    title: "Đã tự động nhận Boot Mode: \(info.chip)",
                    body: "• MAC: \(info.macFull)  |  Flash: \(info.flash)  |  Cổng: \(port)\n• Sẵn sàng: Bấm \"Backup Gốc (4 MB)\" hoặc \"Nạp Firmware Mới\" ngay."
                )
                self.appendLog("\n==> [Tự động] \(info.chip) • MAC: \(info.macFull) • Flash: \(info.flash) (\(port))\n")
            }
        }
    }

    @objc private func onBrowseFw() {
        if isGitHubSource {
            if let url = URL(string: "https://github.com/bixpii/luxpower-dongle-c3/tree/main/firmware") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Chọn file Firmware (.factory.bin)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let cur = fwField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cur.isEmpty {
            let dir = (cur as NSString).deletingLastPathComponent
            if FileManager.default.fileExists(atPath: dir) {
                panel.directoryURL = URL(fileURLWithPath: dir)
            }
        }
        if panel.runModal() == .OK, let url = panel.url {
            fwField.stringValue = url.path
            updateFwMeta()
            savePrefs()
        }
    }

    @objc private func onBrowseBackup() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục lưu file Backup"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let cur = backupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.fileExists(atPath: cur) {
            panel.directoryURL = URL(fileURLWithPath: cur)
        }
        if panel.runModal() == .OK, let url = panel.url {
            backupField.stringValue = url.path
            savePrefs()
        }
    }

    @objc private func onOpenBackupDir() {
        let dir = backupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: dir))
    }

    @objc private func onCopyLog() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(logView.string, forType: .string)
        setStatus(progressBar.doubleValue, "Đã copy log!")
    }

    @objc private func onClearLog() {
        logView.string = ""
    }

    private func appendLog(_ text: String) {
        DispatchQueue.main.async {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: NSColor(calibratedRed: 0.89, green: 0.91, blue: 0.94, alpha: 1.0),
            ]
            self.logView.textStorage?.append(NSAttributedString(string: text, attributes: attrs))
            self.logView.scrollToEndOfDocument(nil)
        }
    }

    private func setStatus(_ pct: Double, _ status: String) {
        DispatchQueue.main.async {
            self.progressBar.doubleValue = pct
            self.statusLabel.stringValue = status
        }
    }

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        DispatchQueue.main.async {
            for b in [self.btnBackup!, self.btnFlash!, self.btnBoth!, self.btnRestore!] {
                b.isEnabled = !busy
            }
            self.fwSourceSegment.isEnabled = !busy
            self.btnBrowseFw.isEnabled = !busy
        }
    }

    private func showAlert(_ title: String, _ message: String, style: NSAlert.Style = .informational) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.alertStyle = style
            alert.addButton(withTitle: "OK")
            alert.beginSheetModal(for: self.window, completionHandler: nil)
        }
    }

    private func validPort() -> String? {
        let port = portPopup.titleOfSelectedItem ?? ""
        if port.isEmpty || port.hasPrefix("(") {
            setBadge("Chưa thấy cổng USB", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Chưa tìm thấy cổng USB-TTL",
                body: "• Cắm cáp USB-TTL vào máy Mac rồi bấm nút \"Làm mới\".\n• Nếu vẫn không thấy /dev/cu.usb*, kiểm tra lại cáp hoặc driver USB-UART (CH340 / CP2102)."
            )
            return nil
        }
        return port
    }

    private func runEsptool(_ args: [String], label: String) -> (Int32, String) {
        appendLog("\n$ python3 -m esptool \(args.joined(separator: " "))\n")
        setStatus(0, label)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = ["-m", "esptool"] + args
        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        var fullOutput = ""
        var lineBuf = ""
        var lastLoggedDecile = -1
        let pctRegex = try? NSRegularExpression(pattern: "\\((\\d+)\\s*%\\)")

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return }
            let chunk = String(data: data, encoding: .utf8) ?? ""
            for ch in chunk {
                if ch == "\u{08}" {
                    if !lineBuf.isEmpty {
                        if let regex = pctRegex {
                            let ns = lineBuf as NSString
                            if let m = regex.firstMatch(in: lineBuf, range: NSRange(location: 0, length: ns.length)),
                               m.numberOfRanges > 1 {
                                let pctStr = ns.substring(with: m.range(at: 1))
                                if let pct = Double(pctStr) {
                                    self.setStatus(pct, "\(label) (\(Int(pct))%)")
                                    let decile = Int(pct) / 10
                                    if decile > lastLoggedDecile && decile <= 10 {
                                        lastLoggedDecile = decile
                                        self.appendLog("  ↳ \(label): \(Int(pct))%\n")
                                    }
                                }
                            }
                        }
                        lineBuf = ""
                    }
                } else if ch == "\r" || ch == "\n" {
                    if !lineBuf.isEmpty {
                        fullOutput += lineBuf + "\n"
                        self.appendLog(lineBuf + "\n")
                        if let regex = pctRegex {
                            let ns = lineBuf as NSString
                            if let m = regex.firstMatch(in: lineBuf, range: NSRange(location: 0, length: ns.length)),
                               m.numberOfRanges > 1 {
                                let pctStr = ns.substring(with: m.range(at: 1))
                                if let pct = Double(pctStr) {
                                    self.setStatus(pct, "\(label) (\(Int(pct))%)")
                                }
                            }
                        }
                        lineBuf = ""
                    }
                } else {
                    lineBuf.append(ch)
                }
            }
        }

        do {
            try proc.run()
        } catch {
            appendLog("Lỗi chạy python3 -m esptool: \(error.localizedDescription)\n")
            return (-1, fullOutput)
        }

        proc.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        let remaining = pipe.fileHandleForReading.readDataToEndOfFile()
        if !remaining.isEmpty, let rest = String(data: remaining, encoding: .utf8) {
            lineBuf += rest
        }
        if !lineBuf.isEmpty {
            fullOutput += lineBuf + "\n"
            appendLog(lineBuf + "\n")
        }

        return (proc.terminationStatus, fullOutput)
    }

    private func extractChipInfo(_ output: String) -> (chip: String, macFull: String, macTag: String, flash: String) {
        let ns = output as NSString
        var macFull = "unknown"
        var macTag = "unknown"
        if let regex = try? NSRegularExpression(pattern: "MAC:\\s*([0-9a-fA-F:]{17})"),
           let m = regex.firstMatch(in: output, range: NSRange(location: 0, length: ns.length)),
           m.numberOfRanges > 1 {
            macFull = ns.substring(with: m.range(at: 1)).lowercased()
            let hex = macFull.replacingOccurrences(of: ":", with: "")
            macTag = String(hex.suffix(6))
        }
        var chip = "ESP32-C3"
        if let regex = try? NSRegularExpression(pattern: "Chip is ([^\\r\\n(]+)"),
           let m = regex.firstMatch(in: output, range: NSRange(location: 0, length: ns.length)),
           m.numberOfRanges > 1 {
            chip = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        }
        var flash = "4MB"
        if let regex = try? NSRegularExpression(pattern: "Embedded Flash ([^\\r\\n]+)"),
           let m = regex.firstMatch(in: output, range: NSRange(location: 0, length: ns.length)),
           m.numberOfRanges > 1 {
            flash = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        }
        return (chip, macFull, macTag, flash)
    }

    private func extractMacTag(_ output: String) -> String {
        extractChipInfo(output).macTag
    }

    private func startTask(_ badgeText: String, _ block: @escaping () -> Void) {
        guard !isBusy else { return }
        savePrefs()
        updateFwMeta()
        setBusy(true)
        setBadge(badgeText, kind: .running)
        setSolution(kind: .running, title: "Đang thực hiện: \(badgeText)", body: "Vui lòng không rút cáp USB-TTL trong quá trình đọc/ghi Flash...")
        DispatchQueue.global(qos: .userInitiated).async {
            self.cancelProbeAndWait()
            defer { self.setBusy(false) }
            block()
        }
    }

    /// Hộp thoại nhập PIN hiện đại trước khi backup; SN sẽ tự động đọc từ Flash. Trả về nil nếu bấm Hủy.
    private func promptBackupPin() -> String? {
        let alert = NSAlert()
        alert.messageText = "Backup Firmware Gốc (4 MB)"
        alert.informativeText = "SN được tự động đọc từ chip. Nhập thêm mã PIN trên vỏ Dongle (nếu muốn):"
        if #available(macOS 11.0, *),
           let img = NSImage(systemSymbolName: "arrow.down.doc.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
            alert.icon = img.withSymbolConfiguration(cfg)
        }
        alert.addButton(withTitle: "Bắt đầu Backup")
        alert.addButton(withTitle: "Hủy")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 76))
        let card = NSView(frame: NSRect(x: 0, y: 4, width: 340, height: 70))
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.borderWidth = 0.75
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor

        let lblPin = NSTextField(labelWithString: "Mã PIN:")
        lblPin.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        lblPin.frame = NSRect(x: 12, y: 36, width: 58, height: 20)

        let pinField = NSTextField(frame: NSRect(x: 74, y: 34, width: 252, height: 24))
        pinField.placeholderString = "Ví dụ: JE82C (có thể bỏ trống)"
        pinField.bezelStyle = .roundedBezel

        let hint = NSTextField(labelWithString: "Lưu dạng: <SN>-<PIN>-stock-backup-<MAC6>.bin")
        hint.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 12, y: 10, width: 316, height: 16)

        card.addSubview(lblPin)
        card.addSubview(pinField)
        card.addSubview(hint)
        container.addSubview(card)

        alert.accessoryView = container
        alert.window.initialFirstResponder = pinField

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return pinField.stringValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .uppercased()
    }

    /// Tự động tìm chuỗi SN (DGxxxxxxxx) trong vùng NVS của file backup gốc 4 MB.
    private func extractSnFromBackup(_ filePath: String) -> String {
        guard let fh = FileHandle(forReadingAtPath: filePath) else { return "" }
        defer { try? fh.close() }
        do {
            try fh.seek(toOffset: 0x9000)
            let data = fh.readData(ofLength: 0x9000)
            let ascii = String(data: data, encoding: .isoLatin1) ?? ""
            guard let regex = try? NSRegularExpression(pattern: "DG[0-9A-Z]{8}") else { return "" }
            let ns = ascii as NSString
            if let m = regex.firstMatch(in: ascii, range: NSRange(location: 0, length: ns.length)) {
                return ns.substring(with: m.range)
            }
        } catch {
            return ""
        }
        return ""
    }

    private func finalizeBackupFile(tempPath: String, dir: String, pin: String, macTag: String) -> (path: String, sn: String) {
        let sn = extractSnFromBackup(tempPath)
        let macUpper = macTag.uppercased()
        let idPart = !sn.isEmpty ? sn : "DONGLE"
        let filename: String
        if !pin.isEmpty {
            filename = "\(idPart)-\(pin)-stock-backup-\(macUpper).bin"
        } else {
            filename = "\(idPart)-stock-backup-\(macUpper).bin"
        }
        let finalPath = (dir as NSString).appendingPathComponent(filename)
        if tempPath != finalPath {
            try? FileManager.default.removeItem(atPath: finalPath)
            try? FileManager.default.moveItem(atPath: tempPath, toPath: finalPath)
        }
        return (finalPath, sn)
    }

    /// Tìm file backup gốc trong thư mục Backup khớp 6 ký tự MAC cuối (không phân biệt hoa/thường).
    private func findBackupFile(in dir: String, macTag: String) -> String? {
        let suffix = "-\(macTag.lowercased()).bin"
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
        let matches = items
            .filter { $0.lowercased().hasSuffix(suffix) && !$0.hasPrefix(".") }
            .sorted { a, b in
                let pa = (dir as NSString).appendingPathComponent(a)
                let pb = (dir as NSString).appendingPathComponent(b)
                let da = (try? FileManager.default.attributesOfItem(atPath: pa)[.modificationDate] as? Date) ?? .distantPast
                let db = (try? FileManager.default.attributesOfItem(atPath: pb)[.modificationDate] as? Date) ?? .distantPast
                return da > db
            }
        guard let first = matches.first else { return nil }
        return (dir as NSString).appendingPathComponent(first)
    }

    @objc private func onRestore() {
        guard let port = validPort() else { return }
        let bkDir = backupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bkDir.isEmpty, FileManager.default.fileExists(atPath: bkDir) else {
            setBadge("Thiếu thư mục", kind: .error)
            setSolution(kind: .error, title: "Giải pháp: Chưa chọn thư mục Backup", body: "Bấm nút \"Chọn thư mục...\" để chọn thư mục đang chứa các file backup gốc (*-MAC6.bin).")
            return
        }
        let baud = baudPopup.titleOfSelectedItem ?? "115200"

        startTask("Tìm bản gốc...") {
            let (rc, out) = self.runEsptool(["--after", "no_reset", "--port", port, "--baud", "115200", "chip_id"], label: "Đọc MAC chip...")
            guard rc == 0 else {
                self.setStatus(0, "Không đọc được chip")
                self.diagnoseAndShowSolution(output: out, context: "Khôi phục Gốc")
                return
            }
            let info = self.extractChipInfo(out)
            let macUpper = info.macTag.uppercased()
            guard let matchPath = self.findBackupFile(in: bkDir, macTag: info.macTag) else {
                self.setStatus(0, "Không thấy bản gốc")
                self.setBadge("Chưa có bản gốc", kind: .error)
                self.setSolution(
                    kind: .error,
                    title: "Không tìm thấy file backup cho MAC ...\(macUpper)",
                    body: "• Đã tìm file có đuôi -\(macUpper).bin trong: \(bkDir)\n• Nếu file backup được lưu ở thư mục khác, hãy chọn lại \"Thư mục Backup\" rồi bấm \"Khôi phục Gốc\" lại."
                )
                return
            }

            let fileName = (matchPath as NSString).lastPathComponent
            let attrs = try? FileManager.default.attributesOfItem(atPath: matchPath)
            let sizeMB = String(format: "%.2f MB", Double((attrs?[.size] as? Int64) ?? 0) / 1048576.0)

            var confirmed = false
            let sem = DispatchSemaphore(value: 0)
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Khôi phục Firmware Gốc"
                alert.informativeText = "Đã tìm thấy đúng bản sao lưu gốc khớp với chip đang kết nối:"
                if #available(macOS 11.0, *),
                   let img = NSImage(systemSymbolName: "arrow.uturn.backward.circle.fill", accessibilityDescription: nil) {
                    let cfg = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
                    alert.icon = img.withSymbolConfiguration(cfg)
                }
                alert.addButton(withTitle: "Khôi phục ngay")
                alert.addButton(withTitle: "Hủy")

                let container = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 108))
                let card = NSView(frame: NSRect(x: 0, y: 24, width: 380, height: 82))
                card.wantsLayer = true
                card.layer?.cornerRadius = 10
                card.layer?.borderWidth = 0.75
                card.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.08).cgColor
                card.layer?.borderColor = NSColor.systemGreen.withAlphaComponent(0.40).cgColor

                func row(_ k: String, _ v: String, y: CGFloat, boldVal: Bool = false) {
                    let kl = NSTextField(labelWithString: k)
                    kl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
                    kl.textColor = .secondaryLabelColor
                    kl.frame = NSRect(x: 12, y: y, width: 78, height: 17)

                    let vl = NSTextField(labelWithString: v)
                    vl.font = NSFont.systemFont(ofSize: 12, weight: boldVal ? .semibold : .regular)
                    vl.lineBreakMode = .byTruncatingMiddle
                    vl.cell?.usesSingleLineMode = true
                    vl.cell?.lineBreakMode = .byTruncatingMiddle
                    vl.frame = NSRect(x: 92, y: y, width: 276, height: 17)

                    card.addSubview(kl)
                    card.addSubview(vl)
                }

                row("File gốc:", fileName, y: 54, boldVal: true)
                row("MAC Chip:", info.macFull, y: 32)
                row("Dung lượng:", "\(sizeMB)  •  Nạp tại offset 0x0", y: 10)

                let warn = NSTextField(labelWithString: "⚠ Thao tác này sẽ ghi đè toàn bộ Flash về bản gốc ban đầu.")
                warn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
                warn.textColor = .systemOrange
                warn.frame = NSRect(x: 2, y: 2, width: 376, height: 16)

                container.addSubview(card)
                container.addSubview(warn)
                alert.accessoryView = container

                confirmed = (alert.runModal() == .alertFirstButtonReturn)
                sem.signal()
            }
            sem.wait()

            guard confirmed else {
                self.appendLog("\n==> Đã hủy Khôi phục Gốc.\n")
                self.setStatus(0, "Đã hủy")
                self.setBadge("Sẵn sàng", kind: .info)
                return
            }

            self.appendLog("\n==> Khôi phục từ: \(matchPath)\n")
            let (rc2, out2) = self.runEsptool(
                ["--chip", "esp32c3", "--port", port, "--baud", baud, "write_flash", "-z", "0x0", matchPath],
                label: "Đang khôi phục gốc"
            )
            if rc2 == 0 {
                self.isBootDetected = false
                self.appendLog("\n==> KHÔI PHỤC FIRMWARE GỐC THÀNH CÔNG!\n")
                self.setStatus(100, "Khôi phục thành công!")
                self.setBadge("Đã về bản gốc", kind: .success)
                self.setSolution(
                    kind: .success,
                    title: "Khôi phục Firmware Gốc thành công!",
                    body: "• Đã nạp lại: \(fileName)\n• Bạn có thể rút cáp USB-TTL và cắm dongle vào Inverter để chạy lại firmware gốc của hãng."
                )
            } else {
                self.setStatus(0, "Lỗi khôi phục")
                self.diagnoseAndShowSolution(output: out2, context: "Khôi phục Gốc")
            }
        }
    }

    @objc private func onBackup() {
        guard let port = validPort() else { return }
        let bkDir = backupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bkDir.isEmpty else {
            setBadge("Thiếu thư mục", kind: .error)
            setSolution(kind: .error, title: "Giải pháp: Chưa chọn thư mục Backup", body: "Bấm nút \"Chọn thư mục...\" ở dòng Thư mục Backup để chọn nơi lưu file.")
            return
        }
        guard let pin = promptBackupPin() else { return }
        try? FileManager.default.createDirectory(atPath: bkDir, withIntermediateDirectories: true)
        let baud = baudPopup.titleOfSelectedItem ?? "115200"

        startTask("Đang Backup...") {
            let (rc, out) = self.runEsptool(["--after", "no_reset", "--port", port, "--baud", "115200", "chip_id"], label: "Đọc MAC chip...")
            guard rc == 0 else {
                self.setStatus(0, "Không đọc được chip")
                self.diagnoseAndShowSolution(output: out, context: "Backup Gốc")
                return
            }
            let tag = self.extractMacTag(out)
            let tmpPath = (bkDir as NSString).appendingPathComponent(".tmp-backup-\(tag).bin")

            let (rc2, out2) = self.runEsptool(
                ["--chip", "esp32c3", "--port", port, "--baud", baud, "--after", "no_reset", "read_flash", "0", "0x400000", tmpPath],
                label: "Đang backup 4 MB"
            )
            if rc2 == 0 {
                let res = self.finalizeBackupFile(tempPath: tmpPath, dir: bkDir, pin: pin, macTag: tag)
                let snNote = res.sn.isEmpty ? "Không thấy SN gốc (đặt theo MAC)" : "Tự động đọc SN: \(res.sn)"
                self.appendLog("\n==> \(snNote)\n==> ĐÃ LƯU BACKUP: \(res.path)\n")
                self.setStatus(100, "Backup hoàn tất!")
                self.setBadge("Backup thành công", kind: .success)
                self.setSolution(
                    kind: .success,
                    title: "Backup thành công 4 MB!",
                    body: "• \(snNote)\n• File: \(res.path)\n• Bo mạch vẫn ở Boot Mode, bạn có thể bấm \"Nạp Firmware Mới\" ngay."
                )
            } else {
                try? FileManager.default.removeItem(atPath: tmpPath)
                self.setStatus(0, "Lỗi backup")
                self.diagnoseAndShowSolution(output: out2, context: "Backup 4 MB")
            }
        }
    }

    /// Chuẩn bị đường dẫn file firmware: kiểm tra file local hoặc tải bản mới nhất từ GitHub.
    private func resolveFirmwarePath(useGitHub: Bool, localPath: String) -> String? {
        if !useGitHub {
            guard !localPath.isEmpty, FileManager.default.fileExists(atPath: localPath) else {
                setStatus(0, "Thiếu file .bin")
                setBadge("Thiếu file .bin", kind: .error)
                setSolution(
                    kind: .error,
                    title: "Giải pháp: Không tìm thấy file Firmware",
                    body: "Bấm nút \"Chọn file...\" để chọn đúng file *.factory.bin trên máy, hoặc chuyển sang nguồn \"GitHub (tự tải mới nhất)\"."
                )
                return nil
            }
            return localPath
        }

        appendLog("\n==> Đang tải firmware mới nhất từ GitHub:\n    \(githubFwURL)\n")
        setStatus(15, "Đang tải từ GitHub...")

        guard let url = URL(string: githubFwURL) else {
            return nil
        }

        var downloadedData: Data?
        var downloadErr: String?
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        req.setValue("LuxPowerDongleFlasher/1.3", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            if let err = err {
                downloadErr = err.localizedDescription
                return
            }
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                downloadErr = "GitHub trả về mã lỗi HTTP \(http.statusCode)"
                return
            }
            guard let data = data, data.count > 100_000 else {
                downloadErr = "File tải về không hợp lệ hoặc quá nhỏ (\(data?.count ?? 0) bytes)."
                return
            }
            downloadedData = data
        }.resume()
        sem.wait()

        if let errMsg = downloadErr {
            appendLog("LỖI TẢI GITHUB: \(errMsg)\n")
            setStatus(0, "Lỗi tải GitHub")
            setBadge("Lỗi tải GitHub", kind: .error)
            setSolution(
                kind: .error,
                title: "Giải pháp: Không tải được firmware từ GitHub",
                body: "• Chi tiết: \(errMsg)\n• Kiểm tra kết nối Internet hoặc repo GitHub đã có file firmware/yan-lux-dongle-firmware.factory.bin chưa.\n• Nếu mất mạng, hãy chuyển sang \"File trên máy\" để nạp file cục bộ."
            )
            return nil
        }

        guard let data = downloadedData else { return nil }
        let tmpPath = (NSTemporaryDirectory() as NSString).appendingPathComponent("yan-lux-dongle-firmware.factory.bin")
        do {
            try data.write(to: URL(fileURLWithPath: tmpPath))
            let mb = String(format: "%.2f MB", Double(data.count) / 1048576.0)
            appendLog("==> Đã tải xong (\(mb)) → \(tmpPath)\n")
            return tmpPath
        } catch {
            appendLog("LỖI LƯU FILE TẠM: \(error.localizedDescription)\n")
            setStatus(0, "Lỗi ghi file")
            return nil
        }
    }

    @objc private func onFlash() {
        guard let port = validPort() else { return }
        let useGitHub = isGitHubSource
        let localFw = fwField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !useGitHub && (localFw.isEmpty || !FileManager.default.fileExists(atPath: localFw)) {
            setBadge("Thiếu file .bin", kind: .error)
            setSolution(kind: .error, title: "Giải pháp: Không tìm thấy file Firmware", body: "Bấm nút \"Chọn file...\" để chọn đúng file *.factory.bin trên máy hoặc chọn nguồn GitHub.")
            return
        }
        let baud = baudPopup.titleOfSelectedItem ?? "115200"

        startTask("Chuẩn bị nạp...") {
            guard let fw = self.resolveFirmwarePath(useGitHub: useGitHub, localPath: localFw) else { return }
            let (rc, out) = self.runEsptool(
                ["--chip", "esp32c3", "--port", port, "--baud", baud, "write_flash", "-z", "0x0", fw],
                label: "Đang nạp firmware"
            )
            if rc == 0 {
                self.isBootDetected = false
                self.appendLog("\n==> NẠP FIRMWARE THÀNH CÔNG!\n")
                self.setStatus(100, "Nạp thành công!")
                self.setBadge("Nạp thành công", kind: .success)
                self.setSolution(
                    kind: .success,
                    title: "Nạp Firmware thành công!",
                    body: "1) Rút cáp USB-TTL và cắm dongle vào Inverter.\n2) Kết nối Wi-Fi dg-<MAC> (mật khẩu 0393656939) → mở http://192.168.4.1 để đặt tên thiết bị & chọn Wi-Fi."
                )
            } else {
                self.setStatus(0, "Lỗi nạp firmware")
                self.diagnoseAndShowSolution(output: out, context: "Nạp Firmware")
            }
        }
    }

    @objc private func onBackupAndFlash() {
        guard let port = validPort() else { return }
        let useGitHub = isGitHubSource
        let localFw = fwField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !useGitHub && (localFw.isEmpty || !FileManager.default.fileExists(atPath: localFw)) {
            setBadge("Thiếu file .bin", kind: .error)
            setSolution(kind: .error, title: "Giải pháp: Không tìm thấy file Firmware", body: "Bấm nút \"Chọn file...\" để chọn đúng file *.factory.bin trên máy hoặc chọn nguồn GitHub.")
            return
        }
        let bkDir = backupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bkDir.isEmpty else {
            setBadge("Thiếu thư mục", kind: .error)
            setSolution(kind: .error, title: "Giải pháp: Chưa chọn thư mục Backup", body: "Bấm nút \"Chọn thư mục...\" để chọn nơi lưu file Backup.")
            return
        }
        guard let pin = promptBackupPin() else { return }
        try? FileManager.default.createDirectory(atPath: bkDir, withIntermediateDirectories: true)
        let baud = baudPopup.titleOfSelectedItem ?? "115200"

        startTask("Backup + Nạp...") {
            guard let fw = self.resolveFirmwarePath(useGitHub: useGitHub, localPath: localFw) else { return }
            let (rc, out) = self.runEsptool(["--after", "no_reset", "--port", port, "--baud", "115200", "chip_id"], label: "Bước 1/3: Đọc MAC")
            guard rc == 0 else {
                self.setStatus(0, "Không đọc được chip")
                self.diagnoseAndShowSolution(output: out, context: "Backup + Nạp")
                return
            }
            let tag = self.extractMacTag(out)
            let tmpPath = (bkDir as NSString).appendingPathComponent(".tmp-backup-\(tag).bin")

            let (rc2, out2) = self.runEsptool(
                ["--chip", "esp32c3", "--port", port, "--baud", baud, "--after", "no_reset", "read_flash", "0", "0x400000", tmpPath],
                label: "Bước 2/3: Backup 4 MB"
            )
            guard rc2 == 0 else {
                try? FileManager.default.removeItem(atPath: tmpPath)
                self.setStatus(0, "Lỗi backup")
                self.diagnoseAndShowSolution(output: out2, context: "Backup 4 MB")
                return
            }
            let res = self.finalizeBackupFile(tempPath: tmpPath, dir: bkDir, pin: pin, macTag: tag)
            self.appendLog("\n==> ĐÃ LƯU BACKUP: \(res.path)\n")

            let (rc3, out3) = self.runEsptool(
                ["--chip", "esp32c3", "--port", port, "--baud", baud, "write_flash", "-z", "0x0", fw],
                label: "Bước 3/3: Nạp firmware"
            )
            if rc3 == 0 {
                self.isBootDetected = false
                self.appendLog("\n==> HOÀN TẤT BACKUP + NẠP FIRMWARE!\n")
                self.setStatus(100, "Backup & Nạp thành công!")
                self.setBadge("Hoàn tất 100%", kind: .success)
                self.setSolution(
                    kind: .success,
                    title: "Hoàn tất Backup + Nạp Firmware!",
                    body: "• Backup: \(res.path)\n• Tiếp theo: Cắm dongle vào Inverter → kết nối Wi-Fi dg-\(tag) (pass 0393656939) → http://192.168.4.1"
                )
            } else {
                self.setStatus(0, "Lỗi nạp firmware")
                self.diagnoseAndShowSolution(output: out3, context: "Nạp Firmware")
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
