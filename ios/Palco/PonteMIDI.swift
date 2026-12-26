import CoreMIDI
import Foundation

/// Liga o Palco aos teclados que o iPad enxerga pelo CoreMIDI (cabo USB).
/// Usar só na fila principal.
final class PonteMIDI {
    struct Porta: Equatable {
        let id: String
        let nome: String
        let fabricante: String

        var json: [String: String] { ["id": id, "nome": nome, "fabricante": fabricante] }
    }

    struct Falha: Error { let status: OSStatus }

    var aoMudar: (() -> Void)?
    var aoReceber: ((_ porta: String, _ bytes: [UInt8]) -> Void)?

    private(set) var entradas: [Porta] = []
    private(set) var saidas: [Porta] = []

    private var cliente = MIDIClientRef()
    private var portaEntrada = MIDIPortRef()
    private var portaSaida = MIDIPortRef()
    private var destinos: [String: MIDIEndpointRef] = [:]
    private var fontes: Set<MIDIEndpointRef> = []

    func abrir() throws {
        if cliente == 0 {
            try conferir(MIDIClientCreateWithBlock("Palco" as CFString, &cliente) { [weak self] _ in
                DispatchQueue.main.async { self?.atualizar() }
            })
        }
        if portaSaida == 0 {
            try conferir(MIDIOutputPortCreate(cliente, "Saída" as CFString, &portaSaida))
        }
        if portaEntrada == 0 {
            try conferir(MIDIInputPortCreateWithBlock(cliente, "Entrada" as CFString, &portaEntrada) { [weak self] lista, origem in
                let id = String(Int32(truncatingIfNeeded: Int(bitPattern: origem)))
                var bytes: [UInt8] = []
                for pacote in lista.unsafeSequence() {
                    // 0xF8 é o relógio do teclado: dezenas por segundo, sem uso no Palco.
                    bytes += pacote.sequence().filter { $0 != 0xF8 }
                }
                guard !bytes.isEmpty else { return }
                DispatchQueue.main.async { self?.aoReceber?(id, bytes) }
            })
        }
        atualizar()
    }

    /// Relê as portas; avisa se um teclado entrou ou saiu.
    func atualizar() {
        guard portaEntrada != 0 else { return }

        let origens = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource).filter { !Self.ehRede($0) }
        let atuais = Set(origens)
        for fonte in fontes.subtracting(atuais) { MIDIPortDisconnectSource(portaEntrada, fonte) }
        for fonte in atuais.subtracting(fontes) {
            MIDIPortConnectSource(portaEntrada, fonte, UnsafeMutableRawPointer(bitPattern: Int(Self.id(fonte))))
        }
        fontes = atuais

        let alvos = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination).filter { !Self.ehRede($0) }
        destinos = Dictionary(alvos.map { (String(Self.id($0)), $0) }, uniquingKeysWith: { a, _ in a })

        let novasEntradas = origens.map(Self.porta), novasSaidas = alvos.map(Self.porta)
        guard novasEntradas != entradas || novasSaidas != saidas else { return }
        entradas = novasEntradas
        saidas = novasSaidas
        aoMudar?()
    }

    func enviar(_ bytes: [UInt8], para id: String) throws {
        guard let destino = destinos[id] else { throw Falha(status: kMIDIUnknownEndpoint) }
        var lista = MIDIPacketList()
        let pacote = MIDIPacketListInit(&lista)
        // MIDIPacketList comporta um pacote de até 256 bytes; o Palco envia no máximo 3 por vez.
        guard !bytes.isEmpty, bytes.count <= 256 else { throw Falha(status: kMIDIMessageSendErr) }
        _ = MIDIPacketListAdd(&lista, MemoryLayout<MIDIPacketList>.size, pacote, 0, bytes.count, bytes)
        try conferir(MIDISend(portaSaida, destino, &lista))
    }

    private func conferir(_ status: OSStatus) throws {
        if status != noErr { throw Falha(status: status) }
    }

    private static func id(_ ponta: MIDIEndpointRef) -> Int32 {
        var valor: Int32 = 0
        MIDIObjectGetIntegerProperty(ponta, kMIDIPropertyUniqueID, &valor)
        return valor
    }

    private static func texto(_ ponta: MIDIEndpointRef, _ propriedade: CFString) -> String? {
        var valor: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(ponta, propriedade, &valor) == noErr else { return nil }
        return valor?.takeRetainedValue() as String?
    }

    /// "Session 1" é a rede MIDI do próprio iPad, não um teclado.
    private static func ehRede(_ ponta: MIDIEndpointRef) -> Bool {
        texto(ponta, kMIDIPropertyDriverOwner) == "com.apple.AppleMIDIRTPDriver"
    }

    private static func porta(_ ponta: MIDIEndpointRef) -> Porta {
        Porta(id: String(id(ponta)),
              nome: texto(ponta, kMIDIPropertyDisplayName) ?? texto(ponta, kMIDIPropertyName) ?? "Teclado",
              fabricante: texto(ponta, kMIDIPropertyManufacturer) ?? "")
    }
}
