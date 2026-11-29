import Foundation

/// Spreadsheets, where the suggestion list stays hidden: there Tab moves to the next cell and ↓ to the cell below,
/// and the list takes both (`SuggestionListNavigator`: ↓ enters the list, a Tab after `tabSettle` takes its first
/// row). A word typed into a cell and a Tab would then insert a suggestion instead of moving on.
/// The red underline is not a list and stays.
public enum Spreadsheets {
    /// Spreadsheet apps (the whole app: every field there is a cell, a formula bar or a sheet name).
    public static let bundleIDs: Set<String> = [
        "com.microsoft.Excel",
        "com.apple.iWork.Numbers",
    ]

    /// DOM classes of a web spreadsheet's cell editor, as Chromium and WebKit expose them (`AXDOMClassList`):
    /// Google Sheets edits a cell in `div.cell-input`.
    static let webCellEditorClasses: Set<String> = ["cell-input"]

    public static func hidesList(bundleID: String?) -> Bool {
        bundleID.map(bundleIDs.contains) ?? false
    }

    /// The focused element is a web spreadsheet's cell editor.
    public static func isWebCellEditor(domClasses: [String]) -> Bool {
        domClasses.contains(where: webCellEditorClasses.contains)
    }
}
