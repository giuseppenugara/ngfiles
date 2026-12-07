// Ngfiles – gestione file a due pannelli per macOS.
// Finestra nativa con l'interfaccia in una WKWebView; tutte le operazioni sui file le fa questo codice Swift
// (FileManager), chiamato dalla pagina con window.webkit.messageHandlers.ng.postMessage({op, ...}).
// Prova da riga di comando: Ngfiles --prova '{"op":"elenco","path":"/tmp"}'
import Cocoa
import WebKit
import UniformTypeIdentifiers

// MARK: - operazioni sui file

struct Errore: Error { let testo: String; init(_ t: String) { testo = t } }

let fm = FileManager.default

func ms(_ d: Date?) -> Double { (d?.timeIntervalSince1970 ?? 0) * 1000 }

func eCartella(_ u: URL) -> Bool {
    var c: ObjCBool = false
    return fm.fileExists(atPath: u.path, isDirectory: &c) && c.boolValue   // segue i collegamenti
}

func elenco(_ path: String, nascosti: Bool) throws -> [String: Any] {
    // i collegamenti simbolici (es. ~/Google Drive → ~/Library/CloudStorage/…) vanno seguiti: si apre la cartella vera
    let dir = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath()
    guard eCartella(dir) else { throw Errore("La cartella non esiste più: \(dir.path)") }
    let chiavi: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                                    .creationDateKey, .contentModificationDateKey, .isHiddenKey, .isSymbolicLinkKey]
    let voci: [URL]
    do {
        voci = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: chiavi,
                                          options: nascosti ? [] : [.skipsHiddenFiles])
    } catch let e as NSError where e.code != NSFileReadNoPermissionError && e.domain == NSCocoaErrorDomain {
        throw Errore("Non posso leggere \(dir.lastPathComponent): \(e.localizedDescription)")
    } catch {
        throw Errore("Non posso leggere \(dir.lastPathComponent): permesso negato. Se è una cartella protetta, autorizza Ngfiles in Impostazioni di Sistema › Privacy e sicurezza › Accesso completo al disco.")
    }
    var out: [[String: Any]] = []
    out.reserveCapacity(voci.count)
    for u in voci {
        let v = try? u.resourceValues(forKeys: Set(chiavi))
        let link = v?.isSymbolicLink ?? false
        var cartella = v?.isDirectory ?? false
        if link { cartella = eCartella(u) }
        out.append([
            "n": u.lastPathComponent,
            "d": cartella,
            "p": v?.isPackage ?? false,
            "s": Double(v?.fileSize ?? 0),
            "c": ms(v?.creationDate),
            "m": ms(v?.contentModificationDate),
            "h": (v?.isHidden ?? false) || u.lastPathComponent.hasPrefix("."),
            "l": link,
        ])
    }
    let vol = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeNameKey])
    let libero = vol?.volumeAvailableCapacityForImportantUsage.map { Double($0) } ?? Double(vol?.volumeAvailableCapacity ?? 0)
    return ["path": dir.path, "voci": out, "libero": libero, "volume": vol?.volumeName ?? ""]
}

func luoghi() -> [String: Any] {
    let casa = fm.homeDirectoryForCurrentUser
    var pref: [[String: String]] = [["nome": "Inizio (\(casa.lastPathComponent))", "path": casa.path]]
    for (nome, sotto) in [("Scrivania", "Desktop"), ("Documenti", "Documents"), ("Download", "Downloads"),
                          ("Immagini", "Pictures"), ("Musica", "Music"), ("Filmati", "Movies")] {
        let p = casa.appendingPathComponent(sotto).path
        if fm.fileExists(atPath: p) { pref.append(["nome": nome, "path": p]) }
    }
    pref.append(["nome": "Applicazioni", "path": "/Applications"])
    let icloud = casa.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs").path
    if fm.fileExists(atPath: icloud) { pref.append(["nome": "iCloud Drive", "path": icloud]) }
    // Google Drive, Dropbox, OneDrive…: stanno in ~/Library/CloudStorage
    let nuvole = casa.appendingPathComponent("Library/CloudStorage")
    for u in (try? fm.contentsOfDirectory(at: nuvole, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] {
        let n = u.lastPathComponent
        let nome = n.hasPrefix("GoogleDrive") ? "Google Drive" : n.hasPrefix("Dropbox") ? "Dropbox"
                 : n.hasPrefix("OneDrive") ? "OneDrive" : (n.components(separatedBy: "-").first ?? n)
        pref.append(["nome": nome, "path": u.path])
    }
    var vol: [[String: String]] = [["nome": "Macintosh HD", "path": "/"]]
    for u in fm.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes]) ?? []
    where u.path.hasPrefix("/Volumes/") {
        let n = ((try? u.resourceValues(forKeys: [.volumeNameKey]))?.volumeName) ?? u.lastPathComponent
        vol.append(["nome": n, "path": u.path])
    }
    return ["casa": casa.path, "preferiti": pref, "volumi": vol]
}

/// "nome copia.ext", "nome copia 2.ext", …
func nomeLibero(_ dir: URL, _ nome: String) -> URL {
    let ext = (nome as NSString).pathExtension
    let base = ext.isEmpty ? nome : (nome as NSString).deletingPathExtension
    var i = 1
    while true {
        let n = base + (i == 1 ? " copia" : " copia \(i)") + (ext.isEmpty ? "" : "." + ext)
        let u = dir.appendingPathComponent(n)
        if !fm.fileExists(atPath: u.path) && (try? u.checkResourceIsReachable()) != true { return u }
        i += 1
    }
}

func esiste(_ u: URL) -> Bool { (try? fm.attributesOfItem(atPath: u.path)) != nil }  // vale anche per i collegamenti rotti

func conflitti(_ sorgenti: [String], _ dest: String) -> [String] {
    let d = URL(fileURLWithPath: dest).standardizedFileURL
    return sorgenti.compactMap { s in
        let src = URL(fileURLWithPath: s).standardizedFileURL
        let t = d.appendingPathComponent(src.lastPathComponent)
        return (t.path != src.path && esiste(t)) ? src.lastPathComponent : nil
    }
}

/// copia o sposta; politica per i nomi già presenti: sostituisci | entrambi | salta
func trasferisci(_ sorgenti: [String], _ dest: String, sposta: Bool, politica: String) throws -> [String: Any] {
    let d = URL(fileURLWithPath: dest).standardizedFileURL
    guard eCartella(d) else { throw Errore("La cartella di destinazione non esiste.") }
    var fatti = 0, saltati = 0
    var errori: [String] = []
    var coppie: [[String]] = []        // [da, a] di ciò che è stato copiato o spostato: serve ad annullare
    var sostituiti: [[String]] = []    // [dove era, dove è nel Cestino] di ciò che è stato sostituito
    for s in sorgenti {
        let src = URL(fileURLWithPath: s).standardizedFileURL
        let nome = src.lastPathComponent
        var t = d.appendingPathComponent(nome)
        if d.path == src.path || d.path.hasPrefix(src.path + "/") {
            errori.append("\(nome): non si può mettere una cartella dentro se stessa"); continue
        }
        if t.path == src.path {            // stessa cartella
            if sposta { saltati += 1; continue }
            t = nomeLibero(d, nome)
        } else if esiste(t) {
            switch politica {
            case "salta": saltati += 1; continue
            case "entrambi": t = nomeLibero(d, nome)
            default:
                do {
                    var nelCestino: NSURL?
                    try fm.trashItem(at: t, resultingItemURL: &nelCestino)
                    if let c = nelCestino?.path { sostituiti.append([t.path, c]) }
                }
                catch { errori.append("\(nome): non riesco a togliere quello che c'era (\(error.localizedDescription))"); continue }
            }
        }
        do {
            if sposta { try fm.moveItem(at: src, to: t) } else { try fm.copyItem(at: src, to: t) }
            fatti += 1
            coppie.append([src.path, t.path])
        } catch {
            errori.append("\(nome): \(error.localizedDescription)")
        }
    }
    return ["fatti": fatti, "saltati": saltati, "errori": errori, "coppie": coppie, "sostituiti": sostituiti]
}

func controllaNome(_ nome: String) throws -> String {
    let n = nome.trimmingCharacters(in: .whitespacesAndNewlines)
    if n.isEmpty || n == "." || n == ".." { throw Errore("Il nome non è valido.") }
    if n.contains("/") || n.contains(":") { throw Errore("Il nome non può contenere / oppure :") }
    return n
}

func rinomina(_ path: String, _ nuovo: String) throws -> String {
    let src = URL(fileURLWithPath: path).standardizedFileURL
    let n = try controllaNome(nuovo)
    let t = src.deletingLastPathComponent().appendingPathComponent(n)
    if t.path == src.path { return n }
    if t.path.lowercased() == src.path.lowercased() {      // cambia solo maiuscole/minuscole
        let tmp = src.deletingLastPathComponent().appendingPathComponent(".ngfiles-\(UUID().uuidString)")
        try fm.moveItem(at: src, to: tmp)
        try fm.moveItem(at: tmp, to: t)
        return n
    }
    if esiste(t) { throw Errore("Esiste già un elemento chiamato «\(n)».") }
    do { try fm.moveItem(at: src, to: t) } catch { throw Errore("Non riesco a rinominare: \(error.localizedDescription)") }
    return n
}

/// Rinomina più elementi in una volta. coppie: [percorso, nuovo nome]. Passa da nomi temporanei, così
/// anche scambi interni al gruppo (1→2, 2→1) funzionano; non sovrascrive mai elementi fuori dal gruppo.
func rinominaGruppo(_ coppie: [[String]]) throws -> [String: Any] {
    var lavori: [(URL, URL)] = []
    var nomi = Set<String>()
    let sorgenti = Set(coppie.compactMap { $0.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path.lowercased() } })
    for c in coppie where c.count == 2 {
        let src = URL(fileURLWithPath: c[0]).standardizedFileURL
        let n = try controllaNome(c[1])
        let t = src.deletingLastPathComponent().appendingPathComponent(n)
        if !nomi.insert(t.path.lowercased()).inserted { throw Errore("Due elementi avrebbero lo stesso nome: «\(n)».") }
        if esiste(t) && !sorgenti.contains(t.path.lowercased()) { throw Errore("Esiste già un elemento chiamato «\(n)».") }
        if t.path != src.path { lavori.append((src, t)) }
    }
    var errori: [String] = []
    var fatte: [[String]] = []          // [nuovo percorso, vecchio percorso]
    var temporanei: [(URL, URL, URL)] = []
    for (src, t) in lavori {
        let tmp = src.deletingLastPathComponent().appendingPathComponent(".ngfiles-\(UUID().uuidString)")
        do { try fm.moveItem(at: src, to: tmp); temporanei.append((tmp, t, src)) }
        catch { errori.append("\(src.lastPathComponent): \(error.localizedDescription)") }
    }
    for (tmp, t, src) in temporanei {
        do { try fm.moveItem(at: tmp, to: t); fatte.append([t.path, src.path]) }
        catch {
            try? fm.moveItem(at: tmp, to: src)
            errori.append("\(src.lastPathComponent): \(error.localizedDescription)")
        }
    }
    return ["fatti": fatte.count, "errori": errori, "coppie": fatte]
}

/// Dati per la finestra Informazioni: tipo, dimensione (anche delle cartelle), date, app che lo apre.
func informazioni(_ paths: [String]) -> [String: Any] {
    var voci: [[String: Any]] = []
    var totale: Double = 0, file = 0, cartelle = 0
    for p in paths {
        let u = URL(fileURLWithPath: p)
        let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .creationDateKey,
                                                .contentModificationDateKey, .localizedTypeDescriptionKey])
        let cartella = (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
        let sz = (v?.isDirectory ?? false) ? (dimensioneCartella(p, canale: 9, gen: 0) ?? 0) : Double(v?.fileSize ?? 0)
        totale += sz
        if cartella { cartelle += 1 } else { file += 1 }
        var app = ""
        if !cartella, let a = NSWorkspace.shared.urlForApplication(toOpen: u) {
            app = fm.displayName(atPath: a.path).replacingOccurrences(of: ".app", with: "")
        }
        voci.append(["n": u.lastPathComponent, "d": cartella, "s": sz, "tipo": v?.localizedTypeDescription ?? "",
                     "c": ms(v?.creationDate), "m": ms(v?.contentModificationDate), "app": app])
    }
    return ["voci": voci, "totale": totale, "file": file, "cartelle": cartelle]
}

func nuovaCartella(_ dir: String, _ nome: String) throws -> String {
    let n = try controllaNome(nome)
    let t = URL(fileURLWithPath: dir).appendingPathComponent(n)
    if esiste(t) { throw Errore("Esiste già un elemento chiamato «\(n)».") }
    do { try fm.createDirectory(at: t, withIntermediateDirectories: false) }
    catch { throw Errore("Non riesco a creare la cartella: \(error.localizedDescription)") }
    return n
}

func elimina(_ paths: [String], definitivo: Bool) -> [String: Any] {
    var fatti = 0
    var errori: [String] = []
    var coppie: [[String]] = []        // [dove era, dove è nel Cestino]
    for p in paths {
        let u = URL(fileURLWithPath: p)
        do {
            if definitivo { try fm.removeItem(at: u) }
            else {
                var nelCestino: NSURL?
                try fm.trashItem(at: u, resultingItemURL: &nelCestino)
                if let c = nelCestino?.path { coppie.append([u.path, c]) }
            }
            fatti += 1
        } catch { errori.append("\(u.lastPathComponent): \(error.localizedDescription)") }
    }
    return ["fatti": fatti, "errori": errori, "coppie": coppie]
}

/// Annulla un'operazione: prima mette nel Cestino ciò che va tolto (le copie fatte), poi rimette ogni elemento
/// dov'era, nell'ordine dato. Non sovrascrive mai: se al posto originale c'è già qualcosa, lo segnala.
func ripristina(cestina: [String], sposta: [[String]]) -> [String: Any] {
    var fatti = 0
    var errori: [String] = []
    for p in cestina {
        let u = URL(fileURLWithPath: p)
        guard esiste(u) else { continue }
        do { try fm.trashItem(at: u, resultingItemURL: nil); fatti += 1 }
        catch { errori.append("\(u.lastPathComponent): \(error.localizedDescription)") }
    }
    for c in sposta where c.count == 2 {
        let da = URL(fileURLWithPath: c[0]), a = URL(fileURLWithPath: c[1])
        if !esiste(da) { errori.append("\(da.lastPathComponent): non lo trovo più dov'era finito"); continue }
        if esiste(a) && da.path.lowercased() != a.path.lowercased() {
            errori.append("\(a.lastPathComponent): al suo posto c'è già un altro elemento con lo stesso nome"); continue
        }
        do {
            try fm.createDirectory(at: a.deletingLastPathComponent(), withIntermediateDirectories: true)
            if da.path.lowercased() == a.path.lowercased() {      // rinomina di sole maiuscole/minuscole
                let tmp = da.deletingLastPathComponent().appendingPathComponent(".ngfiles-\(UUID().uuidString)")
                try fm.moveItem(at: da, to: tmp); try fm.moveItem(at: tmp, to: a)
            } else { try fm.moveItem(at: da, to: a) }
            fatti += 1
        } catch { errori.append("\(a.lastPathComponent): \(error.localizedDescription)") }
    }
    return ["fatti": fatti, "errori": errori]
}

// Dimensione delle cartelle: si contano tutti i file dentro, quindi può volerci un po'. Ogni pannello (canale)
// ha un numero di generazione: quando il pannello cambia cartella lo incrementa e i conteggi in corso si fermano.
let bloccoGen = NSLock()
var generazioni: [Int: Int] = [:]
func generazione(_ c: Int) -> Int { bloccoGen.lock(); defer { bloccoGen.unlock() }; return generazioni[c] ?? 0 }
func nuovaGenerazione(_ c: Int) -> Int {
    bloccoGen.lock(); defer { bloccoGen.unlock() }
    let g = (generazioni[c] ?? 0) + 1; generazioni[c] = g; return g
}
let codeDimensioni = [DispatchQueue(label: "dimensioni-0", qos: .utility), DispatchQueue(label: "dimensioni-1", qos: .utility)]

/// Somma le dimensioni dei file (come il Finder: dimensione dei dati). nil = annullato.
/// Non attraversa altri dischi e salta i contenitori delle altre app (macOS chiederebbe un permesso apposta).
func dimensioneCartella(_ path: String, canale: Int, gen: Int) -> Double? {
    let casa = NSHomeDirectory()
    let salta: Set<String> = [casa + "/Library/Containers", casa + "/Library/Group Containers"]
    var tot: Double = 0
    var n = 0
    var annullato = false
    path.withCString { c in
        let copia = strdup(c)
        defer { free(copia) }
        var argv: [UnsafeMutablePointer<CChar>?] = [copia, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(fts) }
        while let e = fts_read(fts) {
            n += 1
            if n % 4000 == 0 && generazione(canale) != gen { annullato = true; return }
            switch Int32(e.pointee.fts_info) {
            case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
                if let st = e.pointee.fts_statp { tot += Double(st.pointee.st_size) }
            case FTS_D:
                if e.pointee.fts_level > 0, salta.contains(String(cString: e.pointee.fts_path)) { fts_set(fts, e, FTS_SKIP) }
            default: break
            }
        }
    }
    return annullato ? nil : tot
}

/// Esegue un'operazione. Le chiamate lente girano fuori dal thread principale; quelle su NSWorkspace/NSPasteboard no.
func esegui(_ j: [String: Any]) throws -> Any {
    let op = j["op"] as? String ?? ""
    let path = j["path"] as? String ?? ""
    let paths = j["paths"] as? [String] ?? []
    let dest = j["dest"] as? String ?? ""
    switch op {
    case "elenco": return try elenco(path, nascosti: j["nascosti"] as? Bool ?? false)
    case "luoghi": return luoghi()
    case "conflitti": return conflitti(paths, dest)
    case "copia": return try trasferisci(paths, dest, sposta: false, politica: j["politica"] as? String ?? "entrambi")
    case "sposta": return try trasferisci(paths, dest, sposta: true, politica: j["politica"] as? String ?? "salta")
    case "rinomina": return try rinomina(path, j["nome"] as? String ?? "")
    case "cartella": return try nuovaCartella(path, j["nome"] as? String ?? "")
    case "cestino": return elimina(paths, definitivo: false)
    case "elimina": return elimina(paths, definitivo: true)
    case "dimensione":
        let canale = j["canale"] as? Int ?? 0
        return dimensioneCartella(path, canale: canale, gen: j["gen"] as? Int ?? generazione(canale)) as Any? ?? NSNull()
    case "ripristina":
        return ripristina(cestina: j["cestina"] as? [String] ?? [], sposta: j["sposta"] as? [[String]] ?? [])
    case "annullaDimensioni": return nuovaGenerazione(j["canale"] as? Int ?? 0)
    case "rinominaGruppo": return try rinominaGruppo(j["coppie"] as? [[String]] ?? [])
    case "info": return informazioni(paths)
    case "esiste": return eCartella(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
    default: throw Errore("Operazione sconosciuta: \(op)")
    }
}

let opPrincipali: Set<String> = ["apri", "mostra", "pbScrivi", "pbLeggi", "pbTesto", "prefsLeggi", "prefsSalva", "apriCon"]

/// Le app che sanno aprire tutti i file dati, con quella predefinita per prima (al massimo 25).
func appPer(_ paths: [String]) -> [URL] {
    let urls = paths.map { URL(fileURLWithPath: $0) }
    guard let primo = urls.first else { return [] }
    var comuni = NSWorkspace.shared.urlsForApplications(toOpen: primo)
    for u in urls.dropFirst() {
        let ok = Set(NSWorkspace.shared.urlsForApplications(toOpen: u).map { $0.path })
        comuni = comuni.filter { ok.contains($0.path) }
    }
    if let pred = NSWorkspace.shared.urlForApplication(toOpen: primo), comuni.contains(where: { $0.path == pred.path }) {
        comuni.removeAll { $0.path == pred.path }; comuni.insert(pred, at: 0)
    }
    var visti = Set<String>(), out: [URL] = []
    for a in comuni {
        let id = Bundle(url: a)?.bundleIdentifier ?? a.path
        if visti.insert(id).inserted { out.append(a) }
    }
    return Array(out.prefix(25))
}

func nomeApp(_ a: URL) -> String { (fm.displayName(atPath: a.path) as NSString).deletingPathExtension }

func eseguiPrincipale(_ j: [String: Any]) throws -> Any {
    let op = j["op"] as? String ?? ""
    let paths = j["paths"] as? [String] ?? []
    switch op {
    case "apri":
        guard let p = j["path"] as? String else { return false }
        return NSWorkspace.shared.open(URL(fileURLWithPath: p))
    case "mostra":
        NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
        return true
    case "pbScrivi":
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        return pb.changeCount
    case "pbLeggi":
        let pb = NSPasteboard.general
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return ["cc": pb.changeCount, "paths": urls.map { $0.path }]
    case "pbTesto":
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(j["testo"] as? String ?? "", forType: .string)
        return true
    case "apriCon":
        var app = (j["app"] as? String).map { URL(fileURLWithPath: $0) }
        if app == nil {     // «Altro…»: scegli un'app
            let pan = NSOpenPanel()
            pan.title = "Apri con"
            pan.prompt = "Apri"
            pan.directoryURL = URL(fileURLWithPath: "/Applications")
            pan.allowedContentTypes = [.applicationBundle]
            pan.canChooseDirectories = false
            guard pan.runModal() == .OK, let u = pan.url else { return false }
            app = u
        }
        let conf = NSWorkspace.OpenConfiguration()
        conf.activates = true
        NSWorkspace.shared.open(paths.map { URL(fileURLWithPath: $0) }, withApplicationAt: app!, configuration: conf)
        return true
    case "prefsLeggi":
        return UserDefaults.standard.dictionary(forKey: "prefs") ?? [:]
    case "prefsSalva":
        if let p = j["prefs"] as? [String: Any] { UserDefaults.standard.set(p, forKey: "prefs") }
        return true
    default: throw Errore("Operazione sconosciuta: \(op)")
    }
}

// MARK: - app

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply, NSWindowDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var statico: URL!

    func applicationDidFinishLaunching(_ notification: Notification) {
        costruisciMenu()
        costruisciFinestra()
        statico = URL(fileURLWithPath: Bundle.main.resourcePath ?? ".").appendingPathComponent("static")
        webView.loadFileURL(statico.appendingPathComponent("index.html"), allowingReadAccessTo: statico)
    }

    func costruisciFinestra() {
        let conf = WKWebViewConfiguration()
        conf.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "ng")
        webView = WKWebView(frame: .zero, configuration: conf)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Ngfiles"
        window.minSize = NSSize(width: 640, height: 420)
        window.backgroundColor = NSColor(srgbRed: 0x0A / 255, green: 0x1C / 255, blue: 0x21 / 255, alpha: 1)
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = webView
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("NgfilesFinestra")
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // la finestra mostra solo la pagina dell'app (niente file trascinati dentro, niente link)
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let u = action.request.url
        decisionHandler(u?.isFileURL == true && u!.path.hasPrefix(statico.path) ? .allow : .cancel)
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let j = message.body as? [String: Any], let op = j["op"] as? String else {
            replyHandler(nil, "richiesta non valida"); return
        }
        if op == "menu" { replyHandler(mostraMenu(j), nil); return }
        if opPrincipali.contains(op) {
            do { replyHandler(try eseguiPrincipale(j), nil) }
            catch let e as Errore { replyHandler(nil, e.testo) }
            catch { replyHandler(nil, error.localizedDescription) }
            return
        }
        let coda = op == "dimensione" ? codeDimensioni[(j["canale"] as? Int ?? 0) == 1 ? 1 : 0] : DispatchQueue.global(qos: .userInitiated)
        coda.async {
            var r: Any? = nil, err: String? = nil
            do { r = try esegui(j) }
            catch let e as Errore { err = e.testo }
            catch { err = error.localizedDescription }
            DispatchQueue.main.async { replyHandler(r, err) }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = "Ngfiles"; a.informativeText = message; a.runModal(); completionHandler()
    }

    // quando torni all'app, i pannelli si aggiornano
    func applicationDidBecomeActive(_ notification: Notification) {
        webView?.evaluateJavaScript("window.ngAggiorna && ngAggiorna()", completionHandler: nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }

    // MARK: menu del tasto destro
    // La pagina manda le voci ({t: titolo, c: comando, k: tasto, m: "cmd shift opt", off: true} o {sep: true},
    // {sub: "apricon"} per il sottomenu delle app); il menu si apre dove c'è il mouse e risponde col comando scelto.
    var sceltaMenu = ""
    @objc func sceltoMenu(_ sender: NSMenuItem) { sceltaMenu = sender.representedObject as? String ?? "" }

    func mostraMenu(_ j: [String: Any]) -> String {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let paths = j["paths"] as? [String] ?? []
        func aggiungi(_ m: NSMenu, _ titolo: String, _ cmd: String, tasto: String = "", mod: String = "", attiva: Bool = true) -> NSMenuItem {
            let v = NSMenuItem(title: titolo, action: #selector(sceltoMenu(_:)), keyEquivalent: tasto)
            var f: NSEvent.ModifierFlags = []
            if mod.contains("cmd") { f.insert(.command) }
            if mod.contains("shift") { f.insert(.shift) }
            if mod.contains("opt") { f.insert(.option) }
            v.keyEquivalentModifierMask = f
            v.representedObject = cmd
            v.target = self
            v.isEnabled = attiva
            m.addItem(v)
            return v
        }
        for x in j["voci"] as? [[String: Any]] ?? [] {
            if x["sep"] as? Bool == true { menu.addItem(.separator()); continue }
            let titolo = x["t"] as? String ?? ""
            if x["sub"] as? String == "apricon" {
                let v = NSMenuItem(title: titolo, action: nil, keyEquivalent: "")
                let sotto = NSMenu()
                sotto.autoenablesItems = false
                let apps = appPer(paths)
                for (i, a) in apps.enumerated() {
                    let it = aggiungi(sotto, nomeApp(a) + (i == 0 ? " (predefinita)" : ""), "apricon:" + a.path)
                    let ic = NSWorkspace.shared.icon(forFile: a.path); ic.size = NSSize(width: 16, height: 16); it.image = ic
                    if i == 0 && apps.count > 1 { sotto.addItem(.separator()) }
                }
                if !apps.isEmpty { sotto.addItem(.separator()) }
                _ = aggiungi(sotto, "Altro…", "apricon:")
                v.submenu = sotto
                menu.addItem(v)
                continue
            }
            _ = aggiungi(menu, titolo, x["c"] as? String ?? "", tasto: x["k"] as? String ?? "",
                         mod: x["m"] as? String ?? "", attiva: x["off"] as? Bool != true)
        }
        sceltaMenu = ""
        let x = j["x"] as? Double ?? 0, y = j["y"] as? Double ?? 0
        let punto = NSPoint(x: x, y: webView.isFlipped ? y : webView.bounds.height - y)
        menu.popUp(positioning: nil, at: punto, in: webView)
        return sceltaMenu
    }

    @objc func comando(_ sender: NSMenuItem) {
        guard let c = sender.representedObject as? String else { return }
        webView.evaluateJavaScript("ngComando('\(c)')", completionHandler: nil)
    }
    @objc func ricarica(_ sender: Any?) { webView.reload() }
    @objc func annullaMenu(_ sender: Any?) { webView.evaluateJavaScript("ngAnnullaMenu()", completionHandler: nil) }

    func costruisciMenu() {
        let barra = NSMenu()
        func voce(_ menu: NSMenu, _ titolo: String, _ azione: Selector?, _ tasto: String,
                  _ mod: NSEvent.ModifierFlags = .command, cmd: String? = nil) {
            let v = NSMenuItem(title: titolo, action: azione, keyEquivalent: tasto)
            v.keyEquivalentModifierMask = mod
            if let cmd { v.representedObject = cmd; v.target = self }
            menu.addItem(v)
        }
        let c = #selector(comando(_:))
        let app = NSMenu()
        voce(app, "Informazioni su Ngfiles", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "")
        app.addItem(.separator())
        voce(app, "Nascondi Ngfiles", #selector(NSApplication.hide(_:)), "h")
        voce(app, "Nascondi altre", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        app.addItem(.separator())
        voce(app, "Esci da Ngfiles", #selector(NSApplication.terminate(_:)), "q")

        // Le scorciatoie dei file (⌘C, ⌘X, ⌘V, ⌘⌫ …) le gestisce la pagina; qui le voci servono per il mouse.
        let file = NSMenu(title: "Archivio")
        voce(file, "Apri", c, "", cmd: "apri")
        voce(file, "Mostra nel Finder", c, "", cmd: "finder")
        voce(file, "Informazioni", c, "i", cmd: "info")
        voce(file, "Copia percorso", c, "c", [.command, .option], cmd: "percorso")
        file.addItem(.separator())
        voce(file, "Taglia i file", c, "", cmd: "taglia")
        voce(file, "Copia i file", c, "", cmd: "copia")
        voce(file, "Incolla i file", c, "", cmd: "incolla")
        file.addItem(.separator())
        voce(file, "Copia nell'altro pannello", c, "c", [.command, .shift], cmd: "f5")
        voce(file, "Sposta nell'altro pannello", c, "x", [.command, .shift], cmd: "f6")
        voce(file, "Rinomina (anche più file)", c, "\r", [.shift], cmd: "rinomina")
        voce(file, "Nuova cartella", c, "n", [.command, .shift], cmd: "cartella")
        file.addItem(.separator())
        voce(file, "Sposta nel Cestino (⌘⌫)", c, "", cmd: "cestino")
        voce(file, "Elimina definitivamente…", c, "", cmd: "elimina")

        let modifica = NSMenu(title: "Modifica")
        let annullaVoce = NSMenuItem(title: "Annulla", action: #selector(annullaMenu(_:)), keyEquivalent: "z")
        annullaVoce.target = self
        modifica.addItem(annullaVoce)
        voce(modifica, "Ripristina", Selector(("redo:")), "z", [.command, .shift])
        modifica.addItem(.separator())
        voce(modifica, "Taglia", #selector(NSText.cut(_:)), "x")
        voce(modifica, "Copia", #selector(NSText.copy(_:)), "c")
        voce(modifica, "Incolla", #selector(NSText.paste(_:)), "v")
        voce(modifica, "Seleziona tutto", #selector(NSText.selectAll(_:)), "a")

        let vista = NSMenu(title: "Vista")
        voce(vista, "Data di creazione", c, "", cmd: "creato")
        voce(vista, "Data di modifica", c, "", cmd: "modificato")
        voce(vista, "File nascosti", c, "", cmd: "nascosti")
        vista.addItem(.separator())
        voce(vista, "Stessa cartella nell'altro pannello", c, "=", cmd: "uguale")
        voce(vista, "Scambia i pannelli", c, "u", cmd: "scambia")
        vista.addItem(.separator())
        voce(vista, "Aggiorna i pannelli", c, "", cmd: "aggiorna")
        voce(vista, "Ricarica la finestra", #selector(ricarica(_:)), "r", [.command, .shift])
        voce(vista, "Schermo intero", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])

        let finestra = NSMenu(title: "Finestra")
        voce(finestra, "Riduci nel Dock", #selector(NSWindow.performMiniaturize(_:)), "m")
        voce(finestra, "Ridimensiona", #selector(NSWindow.performZoom(_:)), "")
        voce(finestra, "Chiudi", #selector(NSWindow.performClose(_:)), "w")

        for (titolo, sotto) in [("Ngfiles", app), ("Archivio", file), ("Modifica", modifica), ("Vista", vista), ("Finestra", finestra)] {
            let v = NSMenuItem(title: titolo, action: nil, keyEquivalent: "")
            v.submenu = sotto
            barra.addItem(v)
        }
        NSApp.mainMenu = barra
        NSApp.windowsMenu = finestra
    }
}

// MARK: - avvio

let argomenti = CommandLine.arguments
if argomenti.count >= 3, argomenti[1] == "--prova" {
    let j = (try? JSONSerialization.jsonObject(with: Data(argomenti[2].utf8))) as? [String: Any] ?? [:]
    do {
        let op = j["op"] as? String ?? ""
        let r = opPrincipali.contains(op) ? try eseguiPrincipale(j) : try esegui(j)
        let d = try JSONSerialization.data(withJSONObject: ["ok": r], options: [.fragmentsAllowed, .sortedKeys])
        print(String(data: d, encoding: .utf8)!)
    } catch let e as Errore { print("{\"errore\": \"\(e.testo)\"}"); exit(1) }
    catch { print("{\"errore\": \"\(error)\"}"); exit(1) }
    exit(0)
}

let app = NSApplication.shared
let delegato = AppDelegate()
app.delegate = delegato
app.setActivationPolicy(.regular)
app.run()
