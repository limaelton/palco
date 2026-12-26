import CoreMIDI
import WebKit
import XCTest
@testable import Palco

@MainActor
final class PalcoTests: XCTestCase {
    private var webView: WKWebView!

    override func setUp() async throws {
        let app = try XCTUnwrap(UIApplication.shared.delegate as? AppDelegate)
        webView = try XCTUnwrap(app.window?.rootViewController as? PalcoViewController).webView
        try await esperar("document.readyState === 'complete' && !!document.querySelector('[data-a=tab]')")
    }

    func testAbreSoComArquivosDoAplicativo() async throws {
        let fora = try await js("performance.getEntriesByType('resource').filter(function (r) { return r.name.indexOf('palco:') !== 0; }).length")
        XCTAssertEqual(fora as? Int, 0)
        let origem = try await js("location.href") as? String
        XCTAssertEqual(origem, "palco://app/index.html")
    }

    /// Um teclado virtual no lugar do Fantom: a cena sai pela tela de Ajustes e chega como CC0, CC32 e Program Change.
    func testCenaChegaAoTeclado() async throws {
        let recebido = Recebido()
        var cliente = MIDIClientRef(), teclado = MIDIEndpointRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("Teste" as CFString, &cliente, nil), noErr)
        XCTAssertEqual(MIDIDestinationCreateWithBlock(cliente, "FANTOM de teste" as CFString, &teclado) { lista, _ in
            for pacote in lista.unsafeSequence() { recebido.juntar(Array(pacote.sequence())) }
        }, noErr)
        defer { MIDIClientDispose(cliente) }

        _ = try await js("document.querySelector('[data-a=tab][data-id=backup]').click(); true")
        try await esperar("!!document.querySelector('#midi-out') && document.querySelector('#midi-out').selectedOptions[0].text.indexOf('FANTOM de teste') >= 0")
        _ = try await js("""
        var c = document.querySelector('#midi-test'); c.value = 'B002';
        c.dispatchEvent(new Event('input', { bubbles: true }));
        document.querySelector('[data-a=midi-test]').click(); true
        """)
        let esperado: [UInt8] = [0xBF, 0, 85, 0xBF, 32, 1, 0xCF, 1]
        for _ in 0..<50 where recebido.bytes != esperado { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(recebido.bytes, esperado)
    }

    func testMensagemDoTecladoChegaAoPalco() async throws {
        var cliente = MIDIClientRef(), teclado = MIDIEndpointRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("Teste" as CFString, &cliente, nil), noErr)
        XCTAssertEqual(MIDISourceCreate(cliente, "FANTOM de teste" as CFString, &teclado), noErr)
        defer { MIDIClientDispose(cliente) }

        _ = try await js("document.querySelector('[data-a=tab][data-id=backup]').click(); true")
        try await esperar("!!document.querySelector('#midi-log')")
        // A ligação com a porta nova é assíncrona: repete a nota até ela aparecer no monitor.
        for _ in 0..<50 {
            var lista = MIDIPacketList()
            let pacote = MIDIPacketListInit(&lista)
            _ = MIDIPacketListAdd(&lista, MemoryLayout<MIDIPacketList>.size, pacote, 0, 3, [0x90, 60, 100])
            MIDIReceived(teclado, &lista)
            try await Task.sleep(nanoseconds: 100_000_000)
            if try await js("document.querySelector('#midi-log').textContent.indexOf('Recebido') >= 0") as? Bool == true { return }
        }
        XCTFail("A nota do teclado não apareceu no monitor")
    }

    /// O iPadOS pode limpar o localStorage; as músicas têm de voltar do arquivo do aplicativo.
    func testMusicasVoltamSemLocalStorage() async throws {
        let antes = try await js("localStorage.getItem('palco.v1')") as? String
        let marca = "{\"songs\":[{\"id\":\"t1\",\"title\":\"Canção de teste\",\"body\":\"\"}],\"sets\":[],\"seeded\":true}"
        _ = try await webView.callAsyncJavaScript("localStorage.setItem('palco.v1', v); return true;", arguments: ["v": marca], contentWorld: .page)
        _ = try await js("localStorage.removeItem('palco.v1'); window.antiga = true; location.reload(); true")
        try await esperar("!window.antiga && document.readyState === 'complete' && document.body.textContent.indexOf('Canção de teste') >= 0")
        let depois = try await js("localStorage.getItem('palco.v1')") as? String
        XCTAssertEqual(depois, marca)
        if let antes = antes {
            _ = try await webView.callAsyncJavaScript("localStorage.setItem('palco.v1', v); location.reload(); return true;", arguments: ["v": antes], contentWorld: .page)
        }
    }

    /// Com o iPad deitado, a música abre em duas colunas e cabe na tela.
    func testPalcoDeitadoEmDuasColunas() async throws {
        let antes = try await js("localStorage.getItem('palco.v1')") as? String
        let parte = (1...8).map { "{comment: Parte \($0)}\nAm        F         C         G7\nLinha de letra para conferir a tela \($0)" }.joined(separator: "\n\n")
        let musica: [String: Any] = ["id": "t2", "title": "Canção deitada", "artist": "Teste", "key": "Am", "bpm": 90, "dur": 0, "notes": "", "chart": parte, "shift": 0, "scene": ""]
        let dados = String(decoding: try JSONSerialization.data(withJSONObject: ["songs": [musica], "sets": [], "seeded": true] as [String: Any]), as: UTF8.self)
        _ = try await webView.callAsyncJavaScript("localStorage.setItem('palco.v1', v); window.antiga = true; location.reload(); return true;", arguments: ["v": dados], contentWorld: .page)
        try await esperar("!window.antiga && document.readyState === 'complete' && !!document.querySelector('[data-a=play-song]')")

        let cena = try XCTUnwrap(webView.window?.windowScene)
        if #available(iOS 16.0, *) { cena.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) }
        try await esperar("innerWidth > innerHeight")
        _ = try await js("document.querySelector('[data-a=play-song]').click(); true")
        try await esperar("!!document.querySelector('.stbody.cols #stchart')")
        try await Task.sleep(nanoseconds: 1_500_000_000)

        let foto = try await webView.takeSnapshot(configuration: nil)
        if let pasta = ProcessInfo.processInfo.environment["FOTOS"], let png = foto.pngData() {
            try png.write(to: URL(fileURLWithPath: pasta).appendingPathComponent("palco-deitado.png"))
        }
        let colunas = try await js("new Set(Array.from(document.querySelectorAll('#stchart .ln, #stchart .pr')).map(function (l) { return Math.round(l.getBoundingClientRect().left / 100); }).filter(function (x) { return x < Math.floor(innerWidth / 100); })).size") as? Int
        XCTAssertEqual(colunas, 2)

        if #available(iOS 16.0, *) { cena.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
        if let antes = antes {
            _ = try await webView.callAsyncJavaScript("localStorage.setItem('palco.v1', v); location.reload(); return true;", arguments: ["v": antes], contentWorld: .page)
        }
    }

    func testArquivoIlegivelNaoEhApagado() throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try Data("quebrado".utf8).write(to: pasta.appendingPathComponent("palco-dados.json"))
        let dados = Dados(pasta: pasta)
        try dados.guardar("1", em: "palco.v1")
        XCTAssertEqual(Dados(pasta: pasta).valores, ["palco.v1": "1"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: pasta.path).count, 2)
    }

    private func js(_ codigo: String) async throws -> Any? {
        try await webView.evaluateJavaScript(codigo)
    }

    private func esperar(_ condicao: String) async throws {
        for _ in 0..<150 {
            if (try? await js("!!(\(condicao))")) as? Bool == true { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTFail("Tempo esgotado: \(condicao)")
        throw CancellationError()
    }
}

private final class Recebido: @unchecked Sendable {
    private let trava = NSLock()
    private var lista: [UInt8] = []
    var bytes: [UInt8] { trava.lock(); defer { trava.unlock() }; return lista }
    func juntar(_ novos: [UInt8]) { trava.lock(); lista += novos; trava.unlock() }
}
