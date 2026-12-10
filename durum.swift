// ModDeck uzaktan durum dosyası: anahtar üretme, imzalama, doğrulama.
// Kullanım: swift durum.swift <komut>
//   anahtar-uret            Yeni anahtar çifti üretir; gizli anahtar Anahtar Zinciri'ne yazılır (varsa dokunmaz).
//   acik-anahtar            Uygulamalara gömülecek açık anahtarı yazar (gizli değildir).
//   imzala <ayar.json> <cikti.json>   Ayarı imzalayıp zarf dosyasını yazar.
//   dogrula <zarf.json>     Zarfın imzasını denetler, içindeki ayarı yazar.
//   yedek                   Gizli anahtarı panoya kopyalar (ekrana YAZMAZ); parola yöneticisine yapıştırılır.
//   geri-yukle              Panodaki yedeği Anahtar Zinciri'ne yazar (anahtar yoksa).
//
// İmza: ECDSA P-256 + SHA-256, DER biçiminde. Açık anahtar: X.509 SubjectPublicKeyInfo (DER), base64.
// Zarf: {"payload": base64(ayar dosyasının baytları), "sig": base64(DER imza)}. İmza çözülmüş baytların üstündedir.
// Gizli anahtar hiçbir komutta ekrana ya da dosyaya yazılmaz.
import CryptoKit
import Foundation
import Security

let service = "moddeck-durum-imza"
let account = "p256"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func loadKey() -> P256.Signing.PrivateKey? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
    return try? P256.Signing.PrivateKey(rawRepresentation: data)
}

func storeKey(_ key: P256.Signing.PrivateKey) {
    let attributes: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecAttrLabel as String: "ModDeck durum dosyası imza anahtarı",
        kSecValueData as String: key.rawRepresentation,
    ]
    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess else { fail("Anahtar Zinciri'ne yazılamadı (kod \(status)).") }
}

func requireKey() -> P256.Signing.PrivateKey {
    guard let key = loadKey() else { fail("Anahtar Zinciri'nde imza anahtarı yok. Önce: anahtar-uret ya da geri-yukle") }
    return key
}

func publicKeyText(_ key: P256.Signing.PrivateKey) -> String {
    key.publicKey.derRepresentation.base64EncodedString()
}

func pasteboard(write text: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pbcopy")
    let pipe = Pipe()
    process.standardInput = pipe
    try? process.run()
    pipe.fileHandleForWriting.write(Data(text.utf8))
    pipe.fileHandleForWriting.closeFile()
    process.waitUntilExit()
}

func pasteboardRead() -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pbpaste")
    let pipe = Pipe()
    process.standardOutput = pipe
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { fail("Komut gerekli: anahtar-uret | acik-anahtar | imzala | dogrula | yedek | geri-yukle") }

switch command {
case "anahtar-uret":
    if let existing = loadKey() {
        print("Anahtar zaten var, dokunulmadı. Açık anahtar:")
        print(publicKeyText(existing))
    } else {
        let key = P256.Signing.PrivateKey()
        storeKey(key)
        print("Anahtar üretildi ve Anahtar Zinciri'ne yazıldı. Açık anahtar:")
        print(publicKeyText(key))
    }

case "acik-anahtar":
    print(publicKeyText(requireKey()))

case "imzala":
    guard arguments.count == 3 else { fail("Kullanım: imzala <ayar.json> <cikti.json>") }
    guard let payload = FileManager.default.contents(atPath: arguments[1]) else { fail("Okunamadı: \(arguments[1])") }
    guard (try? JSONSerialization.jsonObject(with: payload)) is [String: Any] else { fail("Ayar dosyası geçerli bir JSON nesnesi değil.") }
    let key = requireKey()
    guard let signature = try? key.signature(for: payload) else { fail("İmzalanamadı.") }
    let envelope: [String: String] = [
        "payload": payload.base64EncodedString(),
        "sig": signature.derRepresentation.base64EncodedString(),
    ]
    guard let output = try? JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .prettyPrinted]) else { fail("Zarf yazılamadı.") }
    do { try output.write(to: URL(fileURLWithPath: arguments[2]), options: .atomic) } catch { fail("Yazılamadı: \(arguments[2])") }
    print("İmzalandı: \(arguments[2])")

case "dogrula":
    guard arguments.count == 2 else { fail("Kullanım: dogrula <zarf.json>") }
    guard let data = FileManager.default.contents(atPath: arguments[1]),
          let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
          let payload = envelope["payload"].flatMap({ Data(base64Encoded: $0) }),
          let signatureData = envelope["sig"].flatMap({ Data(base64Encoded: $0) }),
          let signature = try? P256.Signing.ECDSASignature(derRepresentation: signatureData)
    else { fail("Zarf okunamadı.") }
    guard requireKey().publicKey.isValidSignature(signature, for: payload) else { fail("İMZA GEÇERSİZ.") }
    print("İmza geçerli. Ayar:")
    print(String(decoding: payload, as: UTF8.self))

case "yedek":
    pasteboard(write: "moddeck-durum-p256:" + requireKey().rawRepresentation.base64EncodedString())
    print("Gizli anahtar panoya kopyalandı. Parola yöneticine yapıştır, sonra panoyu başka bir şey kopyalayarak temizle.")

case "geri-yukle":
    guard loadKey() == nil else { fail("Anahtar Zinciri'nde zaten bir anahtar var; dokunulmadı.") }
    let text = pasteboardRead()
    let prefix = "moddeck-durum-p256:"
    guard text.hasPrefix(prefix), let raw = Data(base64Encoded: String(text.dropFirst(prefix.count))),
          let key = try? P256.Signing.PrivateKey(rawRepresentation: raw)
    else { fail("Panoda geçerli bir yedek yok.") }
    storeKey(key)
    print("Anahtar geri yüklendi. Açık anahtar:")
    print(publicKeyText(key))

default:
    fail("Bilinmeyen komut: \(command)")
}
