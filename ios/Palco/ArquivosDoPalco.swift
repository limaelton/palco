import Foundation
import WebKit

/// Entrega ao WebKit os arquivos embutidos no aplicativo, em palco://app/. Nada disso passa pela internet.
final class ArquivosDoPalco: NSObject, WKURLSchemeHandler {
    static let esquema = "palco"
    static let inicio = URL(string: "palco://app/index.html")!

    private let dados: Dados
    init(dados: Dados) { self.dados = dados }

    func webView(_ webView: WKWebView, start tarefa: WKURLSchemeTask) {
        let url = tarefa.request.url!
        do {
            guard let (conteudo, tipo) = try arquivo(url.lastPathComponent) else { throw URLError(.fileDoesNotExist) }
            let resposta = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": tipo,
                "Content-Length": String(conteudo.count),
                "Cache-Control": "no-store"
            ])!
            tarefa.didReceive(resposta)
            tarefa.didReceive(conteudo)
            tarefa.didFinish()
        } catch {
            tarefa.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop tarefa: WKURLSchemeTask) {}

    private func arquivo(_ nome: String) throws -> (Data, String)? {
        switch nome {
        case "index.html":
            let html = try texto("index", "html")
            guard let cabeca = html.range(of: "<head>") else { return nil }
            return (Data(html.replacingCharacters(in: cabeca, with: "<head><script src=\"nativo.js\"></script>").utf8), "text/html; charset=utf-8")
        case "nativo.js":
            let versao = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let inicio = try JSONSerialization.data(withJSONObject: ["dados": dados.valores, "versao": versao])
            return (Data("var palcoInicio = ".utf8) + inicio + Data(";\n".utf8) + Data(try texto("nativo", "js").utf8), "text/javascript; charset=utf-8")
        case "icon-180.png":
            return (try Data(contentsOf: endereco("icon-180", "png")), "image/png")
        default:
            return nil
        }
    }

    private func texto(_ nome: String, _ ext: String) throws -> String {
        try String(contentsOf: endereco(nome, ext), encoding: .utf8)
    }

    private func endereco(_ nome: String, _ ext: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: nome, withExtension: ext) else { throw URLError(.fileDoesNotExist) }
        return url
    }
}
