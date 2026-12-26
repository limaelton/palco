import UIKit
import WebKit

final class PalcoViewController: UIViewController {
    private let dados = Dados()
    private let midi = PonteMIDI()
    private(set) var webView: WKWebView!

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(ArquivosDoPalco(dados: dados), forURLScheme: ArquivosDoPalco.esquema)
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "palco")

        let fundo = UIColor(named: "Fundo")
        webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = fundo
        webView.scrollView.backgroundColor = fundo
        // A página já respeita as bordas da tela com env(safe-area-inset-*).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = self
        webView.uiDelegate = self
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        midi.aoMudar = { [weak self] in
            guard let self = self else { return }
            self.chamar("portasMudaram", [self.portas])
        }
        midi.aoReceber = { [weak self] porta, bytes in self?.chamar("midiRecebido", [porta, bytes.map(Int.init)]) }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.midi.atualizar()
        }
        abrirPalco()
    }

    private func abrirPalco() {
        webView.load(URLRequest(url: ArquivosDoPalco.inicio))
    }

    private var portas: [String: Any] {
        ["entradas": midi.entradas.map(\.json), "saidas": midi.saidas.map(\.json)]
    }

    private func chamar(_ funcao: String, _ argumentos: [Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: argumentos) else { return }
        webView.evaluateJavaScript("window.PalcoNativo && PalcoNativo.\(funcao)(...\(String(decoding: json, as: UTF8.self)))", completionHandler: nil)
    }

    private func salvar(_ texto: String, nome: String) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent((nome as NSString).lastPathComponent)
        try texto.write(to: url, atomically: true, encoding: .utf8)
        let folha = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        folha.popoverPresentationController?.sourceView = view
        folha.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        folha.popoverPresentationController?.permittedArrowDirections = []
        present(folha, animated: true)
    }
}

extension PalcoViewController: WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let pedido = message.body as? [String: Any], let tipo = pedido["tipo"] as? String else {
            return replyHandler(nil, "pedido inválido")
        }
        do {
            switch tipo {
            case "guardar":
                guard let chave = pedido["chave"] as? String, let valor = pedido["valor"] as? String else { break }
                try dados.guardar(valor, em: chave)
                return replyHandler(true, nil)
            case "midi-abrir":
                try midi.abrir()
                return replyHandler(portas, nil)
            case "midi-enviar":
                guard let porta = pedido["porta"] as? String, let numeros = pedido["bytes"] as? [NSNumber] else { break }
                try midi.enviar(numeros.map(\.uint8Value), para: porta)
                return replyHandler(true, nil)
            case "tela-acesa":
                UIApplication.shared.isIdleTimerDisabled = pedido["valor"] as? Bool ?? false
                return replyHandler(true, nil)
            case "copiar":
                UIPasteboard.general.string = pedido["texto"] as? String
                return replyHandler(true, nil)
            case "salvar":
                guard let nome = pedido["nome"] as? String, let texto = pedido["texto"] as? String else { break }
                try salvar(texto, nome: nome)
                return replyHandler(true, nil)
            default:
                break
            }
            replyHandler(nil, "pedido inválido: \(tipo)")
        } catch {
            replyHandler(nil, "\(error)")
        }
    }
}

extension PalcoViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor acao: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = acao.request.url, url.scheme == "http" || url.scheme == "https" else { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        if acao.navigationType == .linkActivated { UIApplication.shared.open(url) }
    }

    /// Com pouca memória o iPadOS pode encerrar a página; ela volta com tudo o que estava guardado.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        UIApplication.shared.isIdleTimerDisabled = false
        abrirPalco()
    }
}

extension PalcoViewController: WKUIDelegate {
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let caixa = UIAlertController(title: prompt, message: nil, preferredStyle: .alert)
        caixa.addTextField { $0.text = defaultText }
        caixa.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(nil) })
        caixa.addAction(UIAlertAction(title: "OK", style: .default) { [weak caixa] _ in completionHandler(caixa?.textFields?.first?.text ?? "") })
        present(caixa, animated: true)
    }
}
