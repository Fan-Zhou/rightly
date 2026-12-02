import Foundation
import RightlyCore

enum MixedMenuFixture {
    static let container = URL(fileURLWithPath: "/Work", isDirectory: true)
    static let selection = container.appendingPathComponent("Notes.txt", isDirectory: false)
    static let config = RightlyConfig(menuLayout: (0..<10).flatMap { index -> [MenuNode] in
        let matching = SelectionContextRule(targetKinds: [.file], fileExtensions: ["TXT"])
        let rootRule = index == 2 ? SelectionContextRule(targetKinds: [.folder]) : matching
        return [
            .group(.init(id: "group-\(index)", localizationKey: "menu.openInEditor", icon: .sfSymbol("folder")),
                   children: [
                    .group(.init(id: "nested-\(index)", customTitle: "Tools"), children: [
                        .action(.init(id: "nested-action-\(index)", icon: .appIcon(.terminal), selectionContext: matching),
                                definition: .openInTerminal(app: .terminal)),
                    ]),
                   ]),
            .separator(.init(id: "separator-\(index)")),
            .action(.init(id: "action-\(index)", localizationKey: index == 0 ? "menu.newFile" : "menu.copyPath",
                          icon: .sfSymbol("link"), isEnabled: index != 1, selectionContext: rootRule),
                    definition: index == 0 ? .newFile : .copyPath()),
        ]
    }, fileTemplates: [
        .init(id: "text", name: "Text", extension: "txt", relativePath: "Text.txt"),
        .init(id: "markdown", name: "Markdown", extension: "md", relativePath: "Note.md"),
    ])

    static let sampleCount = 1_000

    static func p95Milliseconds(_ timings: [UInt64]) -> Double {
        let rank = Int((Double(timings.count) * 0.95).rounded(.up))
        return Double(timings.sorted()[rank - 1]) / 1_000_000
    }
}
