import Foundation

/// Músicas, setlists e ajustes, num arquivo do aplicativo que as atualizações preservam.
final class Dados {
    private(set) var valores: [String: String] = [:]
    private let arquivo: URL

    init(pasta: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        arquivo = pasta.appendingPathComponent("palco-dados.json")
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return }
        do {
            valores = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: arquivo))
        } catch {
            // Guarda o arquivo ilegível à parte, para a próxima gravação não passar por cima dele.
            let copia = pasta.appendingPathComponent("palco-dados-ilegivel-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: arquivo, to: copia)
        }
    }

    func guardar(_ valor: String, em chave: String) throws {
        var novos = valores
        novos[chave] = valor
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(novos).write(to: arquivo, options: .atomic)
        valores = novos
    }
}
