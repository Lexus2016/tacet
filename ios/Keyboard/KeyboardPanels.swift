import UIKit

/// The emoji page: recent ones first, then the Unicode groups, with a bar to jump between them.
/// Сторінка емодзі: спершу недавні, далі групи Unicode і смуга для переходу між ними.
final class KeyboardEmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private struct Emoji { let text: String; let toned: Bool }
    private final class Cell: UICollectionViewCell {
        let label = UILabel()
        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .systemFont(ofSize: 30)
            label.textAlignment = .center
            label.frame = contentView.bounds
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(label)
            isAccessibilityElement = true
        }
        required init?(coder: NSCoder) { nil }
    }

    private static let recentKey = "keyboard.recent-emoji"
    private static let symbols = ["clock", "face.smiling", "hand.raised", "leaf", "fork.knife", "soccerball", "car", "lightbulb", "heart", "flag"]
    private static let tones: [Unicode.Scalar] = ["\u{1F3FB}", "\u{1F3FC}", "\u{1F3FD}", "\u{1F3FE}", "\u{1F3FF}"]

    var onPick: ((String) -> Void)?
    var onTouch: (() -> Void)?
    private var groups: [[Emoji]] = []
    private let grid: UICollectionView
    private var tabs: [UIButton] = []

    init(bar: UIStackView) {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = .init(top: 0, left: 0, bottom: 10, right: 0)
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        let recent = (UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []).map { Emoji(text: $0, toned: false) }
        groups = [recent] + Self.load()
        grid.backgroundColor = .clear
        grid.dataSource = self
        grid.delegate = self
        grid.register(Cell.self, forCellWithReuseIdentifier: "emoji")
        grid.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        addSubview(bar)
        let jump = UIStackView()
        jump.distribution = .fillEqually
        for (index, symbol) in Self.symbols.enumerated() {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14)), for: .normal)
            button.tintColor = .secondaryLabel
            button.accessibilityIdentifier = "tacet-emoji-group-\(index)"
            button.addAction(UIAction { [weak self] _ in self?.jump(to: index) }, for: .primaryActionTriggered)
            tabs.append(button)
            jump.addArrangedSubview(button)
        }
        bar.insertArrangedSubview(jump, at: 1)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor), grid.leadingAnchor.constraint(equalTo: leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor), grid.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -4),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor), bar.heightAnchor.constraint(equalToConstant: 43),
        ])
    }
    required init?(coder: NSCoder) { nil }

    private static func load() -> [[Emoji]] {
        guard let url = Bundle.main.url(forResource: "emoji", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var newest = 15
        if #available(iOS 18.4, *) { newest = 16 }
        if #available(iOS 26.4, *) { newest = 17 }
        return text.split(separator: "\n").map { line in
            line.split(separator: " ").compactMap { item in
                var item = item
                if let colon = item.firstIndex(of: ":"), let version = Int(item[..<colon]) {
                    guard version <= newest else { return nil }
                    item = item[item.index(after: colon)...]
                }
                let toned = item.last == "*"
                return Emoji(text: String(toned ? item.dropLast() : item), toned: toned)
            }
        }
    }

    private func jump(to index: Int) {
        onTouch?()
        guard groups.indices.contains(index), !groups[index].isEmpty else { return }
        grid.scrollToItem(at: .init(item: 0, section: index), at: .top, animated: false)
    }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
        let columns = max(8, (view.bounds.width / 46).rounded(.down))
        return CGSize(width: (view.bounds.width / columns).rounded(.down), height: 42)
    }
    func numberOfSections(in view: UICollectionView) -> Int { groups.count }
    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { groups[section].count }
    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: "emoji", for: path)
        (cell as? Cell)?.label.text = groups[path.section][path.item].text
        cell.accessibilityLabel = groups[path.section][path.item].text
        return cell
    }
    func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
        onTouch?()
        pick(groups[path.section][path.item].text)
    }
    func collectionView(_ view: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let path = paths.first, groups[path.section][path.item].toned else { return nil }
        let base = groups[path.section][path.item].text
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(options: .displayInline, children: Self.tones.map { tone in
                let text = Self.toned(base, tone)
                return UIAction(title: text) { _ in self?.pick(text) }
            })
        })
    }

    static func toned(_ emoji: String, _ tone: Unicode.Scalar) -> String {
        var scalars = Array(emoji.unicodeScalars)
        guard !scalars.isEmpty else { return emoji }
        if scalars.count > 1, scalars[1] == "\u{FE0F}" { scalars[1] = tone } else { scalars.insert(tone, at: 1) }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    private func pick(_ text: String) {
        var recent = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
        recent.removeAll { $0 == text }
        recent.insert(text, at: 0)
        UserDefaults.standard.set(Array(recent.prefix(32)), forKey: Self.recentKey)
        onPick?(text)
    }
}

/// Copied texts: a tap inserts, the pin keeps an item, a swipe removes it.
/// Скопійовані тексти: дотик вставляє, шпилька закріплює, змахування прибирає.
final class KeyboardClipboardPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    var onPick: ((String) -> Void)?
    var onTouch: (() -> Void)?
    var onChange: ((KeyboardClipboard) -> Void)?
    var onEnable: (() -> Void)?
    /// The first row stands for a text copied elsewhere that has not been read yet.
    /// Перший рядок — це текст, скопійований деінде, якого ще не прочитано.
    var onPickNew: (() -> Void)?
    private var hasNew = false
    /// Shows saved dictations instead of copied texts. / Показує збережені диктування замість скопійованих текстів.
    private(set) var showsDictations = false
    private var clipboard = KeyboardClipboard()
    private let table = UITableView(frame: .zero, style: .plain)
    private let note = UILabel()
    private let enable = UIButton(configuration: .tinted())

    init(bar: UIStackView) {
        super.init(frame: .zero)
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 46
        table.register(UITableViewCell.self, forCellReuseIdentifier: "item")
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = .secondaryLabel
        note.textAlignment = .center
        note.numberOfLines = 0
        enable.configuration?.title = String(localized: "Turn on clipboard history")
        enable.accessibilityIdentifier = "tacet-clipboard-enable"
        enable.addAction(UIAction { [weak self] _ in self?.onEnable?() }, for: .primaryActionTriggered)
        let empty = UIStackView(arrangedSubviews: [note, enable])
        empty.axis = .vertical
        empty.alignment = .center
        empty.spacing = 10
        for view in [table, empty, bar] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: topAnchor), table.leadingAnchor.constraint(equalTo: leadingAnchor),
            table.trailingAnchor.constraint(equalTo: trailingAnchor), table.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -4),
            empty.centerYAnchor.constraint(equalTo: table.centerYAnchor), empty.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            empty.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor), bar.heightAnchor.constraint(equalToConstant: 43),
        ])
    }
    required init?(coder: NSCoder) { nil }

    func show(_ clipboard: KeyboardClipboard, enabled: Bool, dictations: Bool = false, hasNew: Bool = false) {
        self.hasNew = hasNew && !dictations
        showsDictations = dictations
        self.clipboard = clipboard
        table.reloadData()
        table.isHidden = clipboard.items.isEmpty && !self.hasNew
        enable.isHidden = enabled
        note.isHidden = !table.isHidden
        note.text = dictations ? String(localized: "Texts you dictate with this keyboard are kept here for a week, even if you did not send them. They stay on this iPhone.")
            : enabled ? String(localized: "Copied texts you insert from here stay on this iPhone for a day, pinned ones until you remove them.")
            : String(localized: "Tacet can keep the copied texts you insert from here. They stay on this iPhone for a day. iOS may ask you to allow pasting.")
    }

    func numberOfSections(in view: UITableView) -> Int { 2 }
    func tableView(_ view: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? (hasNew ? 1 : 0) : clipboard.items.count
    }
    func tableView(_ view: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = view.dequeueReusableCell(withIdentifier: "item", for: path)
        if path.section == 0 {
            var content = cell.defaultContentConfiguration()
            content.text = String(localized: "Insert copied text")
            content.textProperties.font = .systemFont(ofSize: 15, weight: .medium)
            content.textProperties.color = .tintColor
            content.image = UIImage(systemName: "doc.on.clipboard")
            content.directionalLayoutMargins = .init(top: 4, leading: 10, bottom: 4, trailing: 4)
            cell.contentConfiguration = content
            cell.backgroundColor = .clear
            cell.accessoryView = nil
            cell.accessibilityIdentifier = "tacet-clipboard-new"
            return cell
        }
        cell.accessibilityIdentifier = nil
        let item = clipboard.ordered[path.row]
        var content = cell.defaultContentConfiguration()
        content.text = item.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        content.textProperties.font = .systemFont(ofSize: 15)
        content.textProperties.numberOfLines = 2
        content.directionalLayoutMargins = .init(top: 4, leading: 10, bottom: 4, trailing: 4)
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        let pin = UIButton(type: .system)
        pin.setImage(UIImage(systemName: item.pinned ? "pin.fill" : "pin"), for: .normal)
        pin.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        pin.accessibilityLabel = String(localized: "Pin")
        pin.addAction(UIAction { [weak self] _ in
            self?.onTouch?()
            self?.change { value in
                guard let index = value.items.firstIndex(where: { $0.id == item.id }) else { return }
                value.items[index].pinned.toggle()
                value.items[index].date = Date()
            }
        }, for: .primaryActionTriggered)
        cell.accessoryView = pin
        return cell
    }
    func tableView(_ view: UITableView, didSelectRowAt path: IndexPath) {
        view.deselectRow(at: path, animated: true)
        onTouch?()
        if path.section == 0 { onPickNew?() } else { onPick?(clipboard.ordered[path.row].text) }
    }
    func tableView(_ view: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        guard path.section == 1 else { return nil }
        let item = clipboard.ordered[path.row]
        let delete = UIContextualAction(style: .destructive, title: nil) { [weak self] _, _, done in
            self?.change { $0.items.removeAll { $0.id == item.id } }
            done(true)
        }
        delete.image = UIImage(systemName: "trash")
        return UISwipeActionsConfiguration(actions: [delete])
    }

    private func change(_ edit: (inout KeyboardClipboard) -> Void) {
        edit(&clipboard)
        show(clipboard, enabled: true, dictations: showsDictations, hasNew: hasNew)
        onChange?(clipboard)
    }
}

/// What a held key offers, above the key: slide to choose, lift to insert.
/// Що пропонує утримана клавіша, над нею: проведіть, щоб обрати, відпустіть, щоб вставити.
final class KeyboardHeldKeys: UIView {
    private var labels: [UILabel] = []
    private(set) var selected = 0
    let options: [String]
    private let width: CGFloat
    /// Near the right edge the choices run leftwards, so the first one is always over the key.
    /// Біля правого краю варіанти йдуть ліворуч, тож перший завжди над клавішею.
    private let leftwards: Bool

    init(options: [String], key: CGRect, inside bounds: CGRect, color: UIColor, accent: UIColor) {
        self.options = options
        width = min(38, (bounds.width - 12) / CGFloat(options.count))
        let total = width * CGFloat(options.count) + 8
        leftwards = key.midX - width / 2 - 4 + total > bounds.width - 2
        let x = leftwards ? key.midX + width / 2 + 4 - total : key.midX - width / 2 - 4
        super.init(frame: CGRect(x: min(max(2, x), bounds.width - total - 2), y: max(0, key.minY - 48), width: total, height: 46))
        backgroundColor = color
        layer.cornerRadius = 12
        isUserInteractionEnabled = false
        tintColor = accent
        for (index, option) in options.enumerated() {
            let place = leftwards ? options.count - 1 - index : index
            let label = UILabel(frame: CGRect(x: 4 + CGFloat(place) * width, y: 4, width: width, height: 38))
            label.text = option
            label.font = .systemFont(ofSize: 23)
            label.textAlignment = .center
            label.layer.cornerRadius = 9
            label.clipsToBounds = true
            addSubview(label)
            labels.append(label)
        }
        select(at: key.midX)
    }
    required init?(coder: NSCoder) { nil }

    @discardableResult
    func select(at x: CGFloat) -> Bool {
        let place = min(max(0, Int((x - frame.minX - 4) / width)), options.count - 1)
        let index = leftwards ? options.count - 1 - place : place
        let changed = index != selected
        selected = index
        for (place, label) in labels.enumerated() {
            label.backgroundColor = place == index ? tintColor : .clear
            label.textColor = place == index ? .white : .label
        }
        return changed
    }
}

/// The keyboard's switches. / Перемикачі клавіатури.
final class KeyboardSettingsPanel: UIView, UITableViewDataSource {
    struct Row {
        let id: String
        let symbol: String
        let title: String
        var isOn: Bool
        /// Returns whether the change was saved. / Повертає, чи зміну збережено.
        let change: (Bool) -> Bool
    }

    var onTouch: (() -> Void)?
    private var rows: [Row]
    private let table = UITableView(frame: .zero, style: .plain)

    init(bar: UIStackView, rows: [Row]) {
        self.rows = rows
        super.init(frame: .zero)
        table.backgroundColor = .clear
        table.dataSource = self
        table.rowHeight = 46
        table.allowsSelection = false
        table.register(UITableViewCell.self, forCellReuseIdentifier: "setting")
        for view in [table, bar] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: topAnchor), table.leadingAnchor.constraint(equalTo: leadingAnchor),
            table.trailingAnchor.constraint(equalTo: trailingAnchor), table.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -4),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor), bar.heightAnchor.constraint(equalToConstant: 43),
        ])
    }
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // More rows wait below. / Нижче є ще рядки.
        if window != nil { DispatchQueue.main.async { [table] in table.flashScrollIndicators() } }
    }

    func tableView(_ view: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }
    func tableView(_ view: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = view.dequeueReusableCell(withIdentifier: "setting", for: path)
        let row = rows[path.row]
        var content = cell.defaultContentConfiguration()
        content.text = row.title
        content.textProperties.font = .systemFont(ofSize: 16)
        content.textProperties.numberOfLines = 1
        content.textProperties.adjustsFontSizeToFitWidth = true
        content.textProperties.minimumScaleFactor = 0.75
        content.image = UIImage(systemName: row.symbol)
        content.imageProperties.reservedLayoutSize = CGSize(width: 26, height: 26)
        content.directionalLayoutMargins = .init(top: 4, leading: 8, bottom: 4, trailing: 8)
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        let toggle = UISwitch()
        toggle.isOn = row.isOn
        toggle.accessibilityLabel = row.title
        toggle.accessibilityIdentifier = "tacet-setting-\(row.id)"
        toggle.addAction(UIAction { [weak self, weak toggle] _ in
            guard let self, let toggle else { return }
            onTouch?()
            if rows[path.row].change(toggle.isOn) { rows[path.row].isOn = toggle.isOn } else { toggle.setOn(rows[path.row].isOn, animated: true) }
        }, for: .valueChanged)
        cell.accessoryView = toggle
        return cell
    }
}

/// The whole text of the field, held as if it were selected: iOS lets no keyboard select text itself.
/// Увесь текст поля, який клавіатура тримає як виділений: iOS не дає клавіатурам виділяти самостійно.
final class KeyboardWholeTextPanel: UIView {
    enum State { case reading, ready(String), listening(String), working(String) }

    var onSpeak: (() -> Void)?
    /// The text is a selected part of the field, not all of it. / Це виділена частина поля, а не все.
    var isPart = false
    private let title = UILabel()
    private let preview = UILabel()
    private let speak = UIButton(configuration: .filled())
    private let tools: [UIView]

    init(bar: UIStackView, tools: [UIView]) {
        self.tools = tools
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.accessibilityIdentifier = "tacet-whole-title"
        preview.font = .systemFont(ofSize: 14)
        preview.textColor = .secondaryLabel
        preview.numberOfLines = 0
        preview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        preview.setContentHuggingPriority(.defaultLow, for: .vertical)
        speak.configuration?.image = UIImage(systemName: "mic.fill")
        speak.configuration?.imagePadding = 8
        speak.configuration?.cornerStyle = .large
        speak.configuration?.titleLineBreakMode = .byTruncatingTail
        speak.accessibilityIdentifier = "tacet-whole-speak"
        speak.addAction(UIAction { [weak self] _ in self?.onSpeak?() }, for: .primaryActionTriggered)
        let stack = UIStackView(arrangedSubviews: [title, preview, speak, bar])
        stack.axis = .vertical
        stack.spacing = 6
        stack.setCustomSpacing(8, after: preview)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            speak.heightAnchor.constraint(equalToConstant: 44), bar.heightAnchor.constraint(equalToConstant: 43),
        ])
        show(.reading)
    }
    required init?(coder: NSCoder) { nil }

    func show(_ state: State) {
        var busy = true
        switch state {
        case .reading:
            title.text = String(localized: "Selecting the text…")
            preview.text = nil
            speak.configuration?.title = String(localized: "Say what to do")
        case .ready(let text), .listening(let text), .working(let text):
            title.text = isPart ? String(localized: "Selected text: \(text.count)")
                : String(localized: "All text selected: \(text.count)")
            if case .ready = state {
                busy = false
                speak.configuration?.title = String(localized: "Say what to do")
                preview.text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            } else {
                preview.text = String(localized: "For example: translate into English, make it shorter, rewrite politely, fix the mistakes.")
                if case .listening = state { speak.configuration?.title = String(localized: "Done") }
                else { speak.configuration?.title = String(localized: "Working…") }
            }
        }
        if case .listening = state { speak.isEnabled = true } else { speak.isEnabled = !busy }
        for tool in tools { tool.alpha = busy ? 0.35 : 1; tool.isUserInteractionEnabled = !busy }
    }
}

/// Named actions as large tiles, three in a row. / Дії з назвами великими плитками, по три в ряд.
final class KeyboardActionsPanel: UIView {
    struct Tile {
        let id: String
        let symbol: String
        let title: String
        var isEnabled = true
        let action: () -> Void
    }

    var onTouch: (() -> Void)?

    init(bar: UIStackView, tiles: [Tile], color: UIColor, tint: UIColor) {
        super.init(frame: .zero)
        let rows = stride(from: 0, to: tiles.count, by: 3).map { start -> UIStackView in
            let row = UIStackView(arrangedSubviews: tiles[start..<min(start + 3, tiles.count)].map { tile in
                var look = UIButton.Configuration.filled()
                look.baseBackgroundColor = color
                look.baseForegroundColor = .label
                look.background.cornerRadius = 10
                look.cornerStyle = .fixed
                look.image = UIImage(systemName: tile.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium))
                look.imageColorTransformer = UIConfigurationColorTransformer { _ in tile.isEnabled ? tint : .tertiaryLabel }
                look.imagePlacement = .top
                look.imagePadding = 6
                look.contentInsets = .init(top: 4, leading: 4, bottom: 4, trailing: 4)
                look.titleAlignment = .center
                look.title = tile.title
                look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                    var attributes = attributes
                    attributes.font = .systemFont(ofSize: 14)
                    let centred = NSMutableParagraphStyle()
                    centred.alignment = .center
                    attributes.paragraphStyle = centred
                    return attributes
                }
                let button = UIButton(configuration: look)
                button.isEnabled = tile.isEnabled
                button.titleLabel?.adjustsFontSizeToFitWidth = true
                button.titleLabel?.minimumScaleFactor = 0.75
                button.accessibilityIdentifier = tile.id
                button.addAction(UIAction { [weak self] _ in self?.onTouch?() }, for: .touchDown)
                button.addAction(UIAction { _ in tile.action() }, for: .primaryActionTriggered)
                return button
            })
            row.distribution = .fillEqually
            row.spacing = 6
            return row
        }
        let grid = UIStackView(arrangedSubviews: rows)
        grid.axis = .vertical
        grid.distribution = .fillEqually
        grid.spacing = 6
        for view in [grid, bar] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor), grid.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3), grid.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor), bar.heightAnchor.constraint(equalToConstant: 43),
        ])
    }
    required init?(coder: NSCoder) { nil }
}
