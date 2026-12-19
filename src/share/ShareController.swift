import UIKit
import UniformTypeIdentifiers

@objc(ShareController)
final class ShareController: UIViewController {
    private let message = UILabel()
    private var started = false
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        preferredContentSize = CGSize(width: 420, height: 260)
        let title = UILabel()
        title.text = "Открыть в AniPad"
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontForContentSizeCategory = true
        message.text = "Проверяем ссылку…"
        message.font = .preferredFont(forTextStyle: .body)
        message.adjustsFontForContentSizeCategory = true
        message.numberOfLines = 0
        let close = UIButton(type: .system)
        close.setTitle("Закрыть", for: .normal)
        close.addTarget(self, action: #selector(done), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [title, message, close])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        load(providers, index: 0)
    }

    private func load(_ providers: [NSItemProvider], index: Int) {
        guard !finished else { return }
        guard index < providers.count else {
            message.text = "Поделитесь HTTPS-ссылкой на AnimeLib, MangaLib, SlashLib, RanobeLib или HentaiLib."
            return
        }
        let provider = providers[index]
        let type = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) ? UTType.url.identifier : UTType.plainText.identifier
        guard provider.hasItemConformingToTypeIdentifier(type) else {
            load(providers, index: index + 1)
            return
        }
        provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] value, _ in
            let raw = (value as? URL)?.absoluteString ?? (value as? String) ?? ""
            let candidate: URL?
            if raw.utf8.count <= 16_384 {
                let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
                candidate = detector?.matches(in: raw, range: NSRange(raw.startIndex..., in: raw))
                    .compactMap { $0.url.flatMap(LinkPolicy.clean) }.first
            } else {
                candidate = nil
            }
            DispatchQueue.main.async {
                guard let self = self, !self.finished else { return }
                if let candidate = candidate {
                    self.open(candidate)
                } else {
                    self.load(providers, index: index + 1)
                }
            }
        }
    }

    private func open(_ link: URL) {
        guard let clean = LinkPolicy.clean(link),
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.er1nz.Anipad.runtime") else {
            message.text = "Не удалось передать ссылку в AniPad. Откройте приложение и повторите попытку."
            return
        }
        do {
            try Data(clean.absoluteString.utf8).write(to: folder.appendingPathComponent("shared.pendingLink"), options: .atomic)
            if OpenAniPad(self) {
                done()
            } else {
                message.text = "Ссылка сохранена. Откройте AniPad, чтобы перейти на страницу."
            }
        } catch {
            message.text = "Не удалось сохранить ссылку. Повторите попытку."
        }
    }

    @objc private func done() {
        guard !finished else { return }
        finished = true
        extensionContext?.completeRequest(returningItems: nil)
    }
}
