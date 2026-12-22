import Foundation

@main struct Export {
    static func main() throws {
        let documents = ["Skydive.txt": Instructions.reference(), "Skydive-rules.txt": Instructions.rules]
        for (name, value) in documents {
            let path = "docs/" + name
            try (value + "\n").write(toFile:path, atomically:true, encoding:.utf8)
        }
    }
}
