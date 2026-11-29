# LeanKeys trong các app dùng hằng ngày: nghiên cứu 2026-11-29

Mục đích: tìm những lỗi gõ tiếng Việt, gợi ý từ và gạch đỏ chính tả mà người dùng LeanKeys gặp trong các app phổ biến trên macOS. Nhóm người dùng: lập trình viên, văn phòng, kế toán, thiết kế, marketing. Mỗi lỗi kèm nguyên nhân và hướng sửa, xếp theo tác động.

## Nguồn

- **Mã LeanKeys** (`main` 28d0b5f):
  - cách gửi phím theo app: `detectMethod()` trong `platforms/macos/RustBridge.swift`, `InjectionTuning`, `BrowserEditorInjection`;
  - các danh sách app: `CodeApps`, `KeyPassthrough`, `Exclusions`;
  - danh sách gợi ý: `CaretLocator`, `SuggestionListNavigator`;
  - gạch đỏ chính tả: `SpellingFieldReader`.
- **Issue GitHub** (tải 2026-11-29): Gõ Nhanh 258, OpenKey 288, EVKey 71, Vikey 70. Lọc theo tên app bằng từ khoá.
- **App cài trên máy này**, đọc bundle ID và framework:
  - Chrome, Safari, Firefox;
  - ChatGPT/Codex, Claude, Cursor, VS Code, Kiro, Qoder, Antigravity, Xcode, Terminal;
  - Word, Excel, PowerPoint, Teams.

  Bundle ID của các app không cài ở đây lấy từ Homebrew cask (phần `zap`).
- **Đo AX trực tiếp trên Codex** (2026-11-29). Chỉ đọc: phím được gửi thẳng vào tiến trình Codex, không đi qua LeanKeys.
- Diễn đàn (tinhte.vn, fptshop). Ít thông tin cụ thể: phần lớn khuyên "cập nhật app" hoặc "loại trừ app khỏi bộ gõ".

Độ tin cậy trong bảng:
- **Cao**: đã đo, hoặc đọc thẳng từ mã.
- **Vừa**: có issue thật kèm lý giải từ mã, nhưng chưa đo trên LeanKeys.
- **Thấp**: giả thuyết.

## Phát hiện về nhận diện app

1. **Codex/ChatGPT là Electron, nhưng LeanKeys không nhận ra.**
   - App `ChatGPT.app` có bundle `com.openai.codex`; cask `chatgpt` của Homebrew cũng trỏ tới bundle này.
   - Framework của nó tên là `Codex Framework.framework`. LeanKeys chỉ tìm `Electron Framework.framework`, nên trong Codex nó:
     - không bật `AXManualAccessibility` (`KeyPassthrough.prepare`);
     - không dùng cách gửi `selection` cho ô ProseMirror (`isElectronApp`), dù ô soạn tin của Codex đúng là ProseMirror (`AXDOMClassList` có `ProseMirror`).
   - Hiện Codex dùng cách gửi `default` (fast 1/3/1.5 ms).
   - Một dấu hiệu Electron đáng tin hơn là khoá `ElectronAsarIntegrity` trong `Info.plist`. Đã thấy khoá này ở Codex, Claude, Cursor, VS Code và Antigravity; Chrome không có.
2. **Cursor bị Gõ Nhanh đặt nhầm tên.** Bundle `com.todesktop.230313mzl4w4u92` là Cursor, nhưng `detectMethod` gọi nó là `slow:claude` và cho độ trễ 8/15/8 ms.
   - `InjectionTuning.tuned["slow:code"]` liệt kê `com.todesktop.cursor`, một ID không ai dùng. Vì vậy Cursor không được mức 1/3/1 + 1 ms đã đo cho VS Code.
   - Trên VS Code, mức 8/25/8 cho p90 khoảng 31 ms và sai chữ ở 30 phím/s (đo 2026-11-25).
3. **Cốc Cốc không có trong danh sách trình duyệt.** Không có bundle ID nào của Cốc Cốc trong `detectMethod`, `InjectionTuning.chromiumBrowsers` hay mã LeanKeys.
   - Thanh địa chỉ và ô có gợi ý của Cốc Cốc vì thế dùng cách gửi `default`, không dùng `emptyCharPrefix`. Đây đúng là loại lỗi "dd → dđ" trên thanh địa chỉ Chromium mà OpenKey từng gặp (#22, #27, #37 có 21 bình luận, #194).
   - **Chưa xác minh được bundle ID** (máy này không cài Cốc Cốc, Homebrew không có cask).
   - Mọi trình duyệt Chromium đều có trình phụ `* Helper (Renderer).app`; Codex có `Codex (Renderer).app`. Nhận diện "Chromium mà không phải Electron" theo dấu hiệu này sẽ bắt được Cốc Cốc cùng các trình duyệt chưa có tên trong danh sách.
4. **Các bản fork của VS Code bị thiếu trong danh sách:**

   | App | Bundle | Cách gửi phím | Trong `CodeApps`? |
   |---|---|---|---|
   | Kiro | `dev.kiro.desktop` | `default` | không |
   | Qoder | `com.qoder.app` | `default` | không |
   | Antigravity IDE | `com.google.antigravity-ide` | `slow:code` | **không** |
   | Windsurf | `com.exafunction.windsurf` | `default` | có |
   | Cursor | `com.todesktop.230313mzl4w4u92` | `slow:claude` | có |

   App không có trong `CodeApps` thì bị viết hoa đầu câu, hiện gợi ý từ và gạch đỏ ngay trong code, và chữ gõ trong terminal tích hợp có thể bị học. App gửi phím kiểu `default` trong Monaco có nguy cơ nhảy chữ (Gõ Nhanh #364 "nhảy loạn xạ chữ trong terminal cursor").
5. **Teams 2** (`com.microsoft.teams2`) và **Zalo** (`com.vng.zalo`) không có cách gửi riêng (`default`). Đã có báo lỗi Teams/Skype thỉnh thoảng không gõ được tiếng Việt (OpenKey #211) và Zalo xung đột khi khởi động cùng máy (OpenKey #185). Chưa đo.

## Bảng xếp hạng

| # | App | Vấn đề | Nguyên nhân | Hướng sửa | Tin cậy |
|---|---|---|---|---|---|
| 1 | Excel, Numbers, Google Sheets | Danh sách gợi ý **nuốt phím Tab và ↓**. Tab sau 120 ms đứng yên chèn từ gợi ý thay vì sang ô bên. ↓ đi vào danh sách thay vì xuống ô dưới. | `SuggestionListNavigator`: Tab nhận dòng đầu sau `tabSettle`; ↓ vào danh sách. Trong bảng tính, hai phím này dùng để di chuyển giữa các ô. | Tắt danh sách gợi ý trong Excel và Numbers. Với Google Sheets/Excel web: tắt khi ô đang gõ là ô của bảng tính (nhận qua lớp DOM), hoặc để Tab/↓ đi thẳng. Thêm test. | Cao (từ mã), chưa thử trong app |
| 2 | Codex / ChatGPT | Gợi ý hiện ở đầu câu trong khi con trỏ ở cuối | Khoảng 1/20 lần đọc ngay sau một lần sửa chữ, ô ProseMirror không trả về con trỏ; `CaretLocator` rơi vào phương án mép trái | **Đã sửa ở [PR #4](https://github.com/anlvdt/LeanKeys/pull/4)**: hỏi lại, dùng con trỏ gần nhất, hoặc ẩn danh sách | Cao (đã đo) |
| 3 | Codex / ChatGPT | Mất chữ, hết gõ được dấu (Gõ Nhanh #391). Codex dùng cách gửi `default` trong ô ProseMirror | Framework đổi tên nên `isElectronApp` trả về false (phát hiện 1) | Nhận Electron qua `ElectronAsarIntegrity`. Ô ProseMirror trong Codex khi đó dùng `selection`, như Claude desktop. Phải gõ thử thật trong Codex trước khi phát hành. | Vừa |
| 4 | Cursor | Độ trễ cao hơn VS Code; dễ sai chữ khi gõ nhanh | Đặt nhầm tên `slow:claude`, ID sai trong danh sách tinh chỉnh (phát hiện 2) | Thêm Cursor vào bảng tinh chỉnh dưới tên `slow:claude`, đo bằng capbench/mixbench trong Cursor | Cao (từ mã) |
| 5 | Cốc Cốc, các trình duyệt Chromium chưa có trong danh sách | Lặp chữ trên thanh địa chỉ và ô có gợi ý ("dđ", "toổng") | Không có trong danh sách trình duyệt (phát hiện 3) | Nhận trình duyệt Chromium qua trình phụ Renderer, khi app không phải Electron. Cách gửi: `emptyCharPrefix` + 1/2/1 ms như Chrome. | Vừa (ID chưa xác minh) |
| 6 | Kiro, Qoder, Antigravity IDE, Windsurf, T3 Code | Viết hoa, gợi ý và gạch đỏ hiện trong code; Kiro/Qoder gửi `default` trong Monaco | Danh sách app lập trình viết tay, thiếu các bản fork mới (phát hiện 4) | Nhận app họ VS Code (Electron + `Contents/Resources/app/out/vs`; có ở VS Code, Cursor, Kiro, Antigravity IDE, không có ở Qoder nên Qoder thêm theo bundle ID). Đưa vào `CodeApps` và cách gửi `slow:code`. | Vừa–cao |
| 7 | Firefox | Thanh địa chỉ: "dd" → "dđ/", "traafn" → "traần/" (Gõ Nhanh #426, còn mở; #21, #94, #218) | Thanh địa chỉ Firefox là `AXComboBox`, nên LeanKeys dùng `sel:combo` (không phải `emptyCharPrefix`) | **Đo 2026-11-29, không sửa.** LeanKeys 1.17, Firefox, phím HID thật, cả cửa sổ riêng tư lẫn cửa sổ thường đang tự điền (`g` → `github.com/`): `dd` → "đ", `traafn` → "trần", `tieengs vieetj` → "tiếng việt", `dduowcj` → "được", `hoom nay` → "hôm nay", `ee` → "ê", `ows` → "ớ", `gias` → "giá", `yeeu` → "yêu", `gif` → "gì". Đều đúng. | Cao (đã đo) |
| 8 | Ô công thức web (Lark Base, Google Sheets) | "toorng" → "toổng" (Gõ Nhanh #340) | Ô có danh sách gợi ý riêng của trang chặn phím xoá lùi | Đo bằng webbench (ô `autocomplete`). Có thể dùng `selection` khi ô có `aria-autocomplete`. | Thấp–vừa |
| 9 | Safari, Mail, app dùng WKWebView | Sau khi WebKit chạy lâu, phím sửa chữ đến sai thứ tự: "ems" → "é" (Vikey #142, OpenKey #247, #257) | Phím xoá lùi đến sau chữ mới, đâu đó giữa event tap và tiến trình web | Chưa có cách sửa chắc chắn. Theo dõi Vikey #142, thử `selection` trong vùng nội dung WebKit. | Thấp |
| 10 | Word, Pages, Notes, Mail, TextEdit, Google Docs | Gạch đỏ hai lớp: của app và của LeanKeys | Gợi ý sửa chính tả bật sẵn ở mọi app; các app này có trình kiểm tra riêng | Tuỳ chọn: tắt gạch đỏ của LeanKeys trong app có trình kiểm tra riêng, hoặc giữ nguyên. Cần người dùng quyết. | Thấp (câu hỏi trải nghiệm) |
| 11 | Arc (Gemini, ChatGPT web) | Con trỏ nhảy về đầu dòng khi gõ (Gõ Nhanh #282) | Chưa rõ; LeanKeys dùng 1/2/1 ms cho Arc | Thử bằng webbench trên Arc nếu cài được | Thấp |
| 12 | ChatGPT Atlas: ô bình luận Facebook | Chữ "ư" mất sau chữ hoa đầu từ: "Hưng" → "Hg" (Gõ Nhanh #384, còn mở) | Chưa rõ (ô Lexical/Draft của Facebook) | Thử bằng webbench, ô Lexical | Thấp |
| 13 | Ghostty, Warp, kitty, Alacritty (khi bật tiếng Việt) | Độ trễ cao: 8/25/8 ms chưa tinh chỉnh | Chưa đo | Đo bằng mixbench/capbench. Terminal vẫn để phím đi thẳng theo mặc định. | Vừa |
| 14 | Teams 2, Zalo | Thỉnh thoảng không gõ được tiếng Việt (OpenKey #211, #185) | Chưa rõ; dùng cách gửi `default` | Đo trước, chưa sửa | Thấp |
| 15 | Photoshop, Illustrator, InDesign | Nuốt chữ khi gõ nhanh (Gõ Nhanh #413, đã sửa ở 1.0.161 bằng `charByChar`). Trên Windows, gõ tắt bằng Space làm kẹt công cụ bàn tay (OpenKey #117). | LeanKeys đã có `charByChar` cho `com.adobe.*` (theo v1.0.165) | Kiểm tra lại khi có máy cài Adobe. Gõ tắt trong Adobe nên để mặc định tắt. | Thấp |
| 16 | Figma, Canva | Ô chữ trên canvas không có AX, nên không có gợi ý hay gạch đỏ | Không phải lỗi: `CaretLocator` trả về nil thì danh sách ẩn | Không sửa | Cao |
| 17 | Claude desktop | ProseMirror mất phím xoá lùi | Đã sửa trước đây (`sel:prosemirror`) | Không sửa | Cao |
| 18 | Excel: ô đầu tiên | "kết" → "ết" (Gõ Nhanh #36) | Đã sửa trong Gõ Nhanh (cách gửi `slow`); LeanKeys thừa hưởng | Không sửa | Cao |

## Đề xuất làm trước

1. **#1 bảng tính.** Rủi ro cao nhất cho dân văn phòng và kế toán, sửa nhỏ, test thuần.
2. **#4 Cursor** và **#6 họ VS Code.** Sửa danh sách, test thuần. Đo lại Cursor bằng bench.
3. **#3 Codex Electron** và **#5 trình duyệt Chromium chưa có tên.** Cùng một cơ chế nhận diện mới. Phải gõ thử thật: Codex (tôi không gõ vào ô của người dùng) và một trình duyệt Chromium ngoài danh sách.
4. **#7 Firefox.** Đo bằng webbench rồi mới quyết.

Các mục còn lại để sau, hoặc chỉ ghi nhận.

## Quy tắc khi thử trên máy này

- Sao lưu `~/Library/Application Support/LeanKeys/*.bin` và clipboard trước khi gõ thử.
- Kiểm tra app đang ở trước ngay trước mỗi loạt phím.
- **Không gửi phím vào ô của app người dùng đang dùng**: ngày 2026-11-29 phím thử đã lẫn vào bản nháp Codex của người dùng. Thử trong trang hoặc app riêng do phiên thử tự mở.
- Từ một chương trình dòng lệnh, `NSWorkspace.frontmostApplication` không cập nhật (không có run loop), và `AXFocusedApplication` của phần tử system-wide trả về −25204. Hỏi `kAXFrontmostAttribute` của từng app thay vào đó.

## Đã làm (nhánh `feat/everyday-apps`, 2026-11-29)

| # | Thay đổi | Thử thật với bản dev |
|---|---|---|
| 1 | `Spreadsheets`: không hiện danh sách gợi ý trong Excel, Numbers, ô `div.cell-input` của Google Sheets | Excel: `anh dduw` ⇥ `cais nay ddeepj` ⇥ `keets quar` ↩ ra "anh đư", "cái nay đệp", "kết quả"; Tab sang ô bên, ↓/↩ xuống dòng, không có danh sách. Google Sheets: chưa thử. |
| 4 + 6 | `CodeApps.isVSCodeFamily`: Cursor, Kiro, Qoder, Windsurf, Antigravity IDE là app lập trình, nhận `slow:code` và độ trễ 1/3/1 + 1 ms của VS Code | Cursor: nhật ký `slow:code ... delays=(1000, 3000, 1000)` (trước: `slow:claude` 8/15/8). `tieengs vieetj dduowcj khoong hoom nay ddeepj trowif` ra đúng. |
| 3 + 5 | `AppKind`: Electron nhận qua `ElectronAsarIntegrity`, trình duyệt Chromium nhận qua trình phụ Renderer + xử lý liên kết http(s) | Codex (người dùng tự gõ): `sel:prosemirror [com.openai.codex]`, 6 lần sửa đi bằng `selection`; người dùng xác nhận chữ đúng. Cốc Cốc: chưa thử (máy không cài). |
| 7 | Không sửa | Xem bảng ở trên. |

Một lần lẫn focus: VibeFloat (`com.aspect.floatvideo`) giành focus giữa lúc gõ thử trong Excel, một phím "n" rơi vào nó. Từ "cursor" thành "củo" là lỗi của lõi (giống Gõ Nhanh #115), không thuộc đợt này.
