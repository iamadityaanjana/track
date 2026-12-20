import SwiftUI

enum ChatWidget: Codable, Equatable {
    case day(Date)
    case week(Date)
    case preview(SchedulePreview)
    case stats
    case prediction
    case checkIn
    case health
    case deleteConfirm(DeletePreview)
}

struct DeletePreview: Codable, Equatable, Identifiable {
    var id = UUID()
    var lines: [String]
    var taskIDs: [UUID]
    var sessionIDs: [UUID]
    var day: Date
    var applied = false
    var discarded = false
}

struct SchedulePreview: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var lines: [String]
    var warnings: [String]
    var plan: TrainingPlan
    var applied = false
    var discarded = false
}

enum ChatMarkdown {
    /// Splits a reply into blocks so headings, bullets, and numbered lists render instead of showing raw symbols.
    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []

        func flush() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph = []
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                blocks.append(.heading(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flush()
                blocks.append(.bullet(String(line.dropFirst(2))))
            } else if let match = line.range(of: #"^\d+[\.\)] "#, options: .regularExpression) {
                flush()
                blocks.append(.numbered(String(line[..<match.upperBound]).trimmingCharacters(in: .whitespaces), String(line[match.upperBound...])))
            } else if line.hasPrefix("```") {
                flush()
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }

    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    enum Block: Equatable {
        case paragraph(String)
        case heading(String)
        case bullet(String)
        case numbered(String, String)
    }
}

struct MarkdownText: View {
    let text: String
    var size: CGFloat = 15
    var color: Color = Color(white: 0.28)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ChatMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let value):
                    Text(ChatMarkdown.inline(value))
                        .font(AppFont.regular(size))
                case .heading(let value):
                    Text(ChatMarkdown.inline(value))
                        .font(AppFont.semibold(size + 2))
                        .padding(.top, 4)
                case .bullet(let value):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").font(AppFont.regular(size))
                        Text(ChatMarkdown.inline(value)).font(AppFont.regular(size))
                    }
                case .numbered(let number, let value):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(number).font(AppFont.medium(size))
                        Text(ChatMarkdown.inline(value)).font(AppFont.regular(size))
                    }
                }
            }
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
