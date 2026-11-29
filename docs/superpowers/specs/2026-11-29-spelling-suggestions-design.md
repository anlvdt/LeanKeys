# Gợi ý sửa từ gõ sai (2026-11-29)

## Mục đích

Người dùng gõ sai một từ (`khogn`, `nguoi`, `trơif`, `tiêngd`) thì LeanKeys đưa ra từ đúng để chọn, thay vì bắt người dùng xoá đi gõ lại. Có hai lúc dùng:

1. **Ngay khi dừng tay:** từ ngay trước con trỏ sai thì danh sách sửa hiện ở con trỏ.
2. **Khi đọc lại:** từ sai trong ô đang gõ có gạch đỏ ở dưới. Rê chuột lên từ đó thì danh sách sửa hiện dưới từ, bấm vào một dòng để thay.

## Người dùng đã chốt

- Danh sách sửa hiện **khi người dùng ngừng gõ**, không hiện giữa lúc đang gõ liền tay.
- Có **gạch đỏ** dưới từ sai và **rê chuột** lên để xem gợi ý.
- Một **công tắc riêng "Gợi ý sửa từ gõ sai"**, **bật sẵn**. Không phụ thuộc "Gợi ý từ", vốn tắt sẵn.
- Dùng **bộ chính tả của macOS** (`NSSpellChecker`, tiếng Việt `vi` và tiếng Anh `en`) để biết từ sai và lấy từ sửa (cách 1 trong 3 cách bên dưới).

## Mục tiêu, không làm, không được xảy ra

**Mục tiêu**
- Bắt lỗi gõ thường gặp: đảo chữ, thiếu mũ hoặc móc, dấu sai chỗ, thừa hoặc thiếu một phím, sót phím Telex (`trơif`).
- Không làm chậm gõ phím.

**Không làm trong bản này**
- Không có nút "Bỏ qua từ này" hay "Thêm vào từ điển". Nút đó sẽ phải lưu chữ người dùng, nên phải qua hộp đồng ý.
- Không tự thay từ. Tự sửa là việc của Vikey.
- Không chạy trong Terminal, trình soạn code, ô mật khẩu, máy điều khiển từ xa hay ứng dụng đã loại trừ.
- Không sửa ngữ pháp, không sửa theo ngữ cảnh.

**Không được xảy ra (có thì coi như hỏng dù vẫn "chạy")**
- Gạch đỏ dày đặc trên chữ đúng: tên riêng, viết tắt hay gõ (ntn, cta, ko), từ tiếng Anh, URL, mã.
- Gõ phím bị khựng, hoặc Tab, Enter, ⌥1–3 bị nuốt khi người dùng không định chọn.
- Vạch đỏ lệch khỏi chữ, hoặc nằm lại trên màn hình sau khi ô đã đổi.
- Thay nhầm từ, hoặc con trỏ nhảy đi chỗ khác sau khi thay.
- Ghi chữ người dùng gõ ra đĩa hoặc ra nhật ký gỡ lỗi.

## Ràng buộc

- Không sửa `core/` và `vendor/vikey/`. Sửa file gốc Gõ Nhanh (`platforms/macos/*`) chỉ trong `LEANKEYS-HOOK`, có đăng ký ở `sync/hooks.txt`. `sync/check-divergence.sh v1.0.165` phải trả về 0.
- **Quyền riêng tư:** tính năng này không lưu và không học gì từ chữ người dùng gõ, nên được bật sẵn. Phải có test trong `PrivacyDefaultsTests` khẳng định điều đó (xem phần Kiểm thử).
- Nhánh `fix/caret-list-placement` (chưa merge) sửa `CaretLocator` và `CandidatePanelController.panelOrigin`. Không sửa lại những chỗ đó ở đây, để hai nhánh ghép vào nhau không xung đột. Gọi `CaretLocator` và panel như hiện có.
- Mọi lời gọi Trợ năng (AX) đều chạy ngoài luồng xử lý phím. Dùng `axQueue` riêng, giống `PredictionController`.

## Các cách đã cân nhắc

| Cách | Ưu | Nhược | Kết quả |
|---|---|---|---|
| **1. `NSSpellChecker` vi + en, lọc thêm bằng dữ liệu LeanKeys và Vikey** | Chạy trên chữ đang hiện, có dấu hay không đều được. Chạy ngoài luồng phím, không làm chậm gõ khi quét cả đoạn. Ít code. Thử nhanh cho kết quả tốt: `khogn`→không, `nguoi`/`ngừoi`→người, `tiêngd`→tiếng, `trơif`→trời, `teh`→the. Các từ đúng "không", "hôm", "nay" không bị báo sai. | Có chỗ khác từ điển của Vikey (ví dụ "đuợc" kiểu bỏ dấu cũ được coi là đúng). | **Người dùng chọn** |
| 2. Engine Vikey (`TouchModel::candidates` + `vAutoSwitchWordScore`) | Khớp với Tự sửa. | Chỉ chạy được trên luồng phím, vì engine giữ trạng thái chung và phải phát lại phím. Mỗi từ cần vài trăm lần thử, nên quét cả đoạn để gạch đỏ sẽ làm khựng gõ. Phải đổi ngược chữ có dấu về phím Telex. | Bỏ |
| 3. Vikey cho con trỏ, macOS cho gạch đỏ | | Hai kết luận khác nhau: một từ có thể bị gạch đỏ nhưng ở con trỏ lại không có gợi ý. | Bỏ |

## Thiết kế

### A. Bộ kiểm tra: `SpellingChecker` (LeanKeysKit, phần lõi không dính UI)

`func corrections(for word: String, context: SpellingContext) -> [String]?`
- Trả `nil` khi từ không bị coi là sai.
- Trả tối đa 3 từ sửa khi từ sai. Mảng rỗng nghĩa là sai nhưng không có từ sửa. Khi đó không hiện danh sách, nhưng vẫn gạch đỏ.

Một từ bị coi là **sai** khi đúng tất cả các điều sau:
1. Chỉ gồm chữ cái (Latin, có dấu tiếng Việt hoặc không) và dài từ 2 ký tự trở lên. Từ có chữ số, `_`, `@`, `/`, `.` ở giữa, hoặc nằm trong URL hay email thì bỏ qua.
2. Không phải chữ in hoa toàn bộ (viết tắt), và không có chữ hoa sau chữ đầu (`iPhone`, `LeanKeys`).
3. `NSSpellChecker` báo sai với `vi`, **và** cũng báo sai với `en`.
4. Không nằm trong `KeepWords` của Vikey (16 nghìn từ người ta hay gõ). Shim export một hàm mới `lk_vikey_is_keep_word(const char*)`, `#include` thẳng `vendor/vikey/Engine/KeepWords.inc`. Danh sách này viết không dấu, nên chỉ tra từ không dấu.
5. Không phải tên riêng LeanKeys đã học (`LearnedNames`, chỉ đọc), không phải chữ gõ tắt của người dùng, và không nằm trong danh sách tên riêng có sẵn (`ProperNouns.json`).
6. Không nằm trong danh sách "người dùng vừa giữ nguyên" (mục D). Danh sách này chỉ nằm trong bộ nhớ.

Chữ hoa: một từ viết hoa chữ đầu vẫn được kiểm tra bình thường. Lý do: tên riêng chưa học (Nguyễn, Hà Nội) thường đã có trong từ điển `vi`.

**Thứ tự từ sửa:**
- Từ có ký tự chỉ tiếng Việt mới có (dấu thanh, ă â đ ê ô ơ ư): chỉ lấy gợi ý `vi`.
- Từ không dấu: lấy xen kẽ, bắt đầu bằng ngôn ngữ đang gõ (Việt hay Anh, theo `EngineRouter.currentVietnamese`).
- Bỏ trùng (không phân biệt hoa thường), lấy tối đa 3.
- Giữ kiểu hoa của từ gốc: `Khogn` → `Không`.
- Gợi ý của macOS có thể trả từ viết hoa ("Không"). Từ gốc viết thường thì từ sửa cũng viết thường.

`NSSpellChecker` nằm sau một protocol (`SpellingOracle`), để test không phụ thuộc vào từ điển trên máy. Cache theo từ, khoảng 2.000 mục, chỉ trong bộ nhớ.

### B. Danh sách ở con trỏ (dùng lại `PredictionController`)

- Thêm loại dòng `PredictionCandidate.Kind.correction`.
- `PredictionController` có thêm `spellingEnabled` (khoá `LeanKeys.spelling.enabled`, chưa đặt thì coi là bật). Refresh chạy khi `enabled || spellingEnabled`. Trong `RustBridge`, `schedulePredictionRefresh` hiện chặn bằng `guard PredictionController.shared.enabled`. Sửa thành gọi một thuộc tính mới, nằm trong khối HOOK `engine-dispatch` có sẵn.
- **Từ cần kiểm tra:**
  - Đang gõ dở: `mirror.currentWord`. Chỉ kiểm tra khi từ dài từ 3 chữ trở lên.
  - Vừa gõ xong: chữ ngay trước con trỏ là các ký tự ngắt (dấu cách, `, . ; : ! ?`), trước nó là một từ.
  - Chữ lấy từ `TextMirror`. Mirror không chắc nội dung (đã có click hoặc dán) thì bỏ qua.
- Từ sai và có từ sửa:
  - Các dòng sửa thay hẳn các dòng gợi ý từ, vì gợi ý hoàn thành một tiền tố sai thì vô nghĩa.
  - `deleteCount` = độ dài từ sai + các ký tự ngắt phía sau. `insertion` = từ sửa + đúng các ký tự ngắt đó.
- **Chờ dừng tay:** dòng `.correction` luôn chờ `SuggestionPause`, không hiện ngay như dòng gõ tắt.
- Khi "Gợi ý từ" tắt nhưng "Gợi ý sửa" bật: chỉ có dòng sửa, không hỏi QuickType, không dự đoán từ.
- `SuggestionGate` cho dòng `.correction` đi qua mà không cần luật "tiết kiệm ≥ 2 phím". Tối đa 3 dòng thay vì 2.
- Phím nhận giữ nguyên như danh sách hiện có: ↓↑, Tab (sau 250 ms đứng yên), Enter khi đã chọn dòng, ⌥1–3, bấm chuột, Esc.
- Nhận dòng sửa thì đi qua `acceptCandidate` → `router.resetWordAfterPrediction`, như hiện tại. Sau khi nhận không nối tiếp gợi ý.
- **Quan hệ với Tự sửa:**
  - Vikey sửa ở phím ngắt, trước lúc dừng tay, nên LeanKeys chỉ thấy và kiểm tra kết quả cuối cùng.
  - Vừa có ⌫⌫ (Vikey hoàn tác Tự sửa, hoặc `UndoLearning` nhận một sự kiện undo): từ được đưa trở lại là từ người dùng **cố ý giữ**. Không gợi ý sửa từ đó và đưa nó vào danh sách "vừa giữ nguyên".

### C. Gạch đỏ: `SpellingOverlayController`

**Lúc quét:** mỗi khi dừng tay (cùng nhịp `SuggestionPause`), khi ô nhận con trỏ, và sau khi một từ vừa được thay. Quét chạy trên `axQueue`:
1. Lấy phần tử đang focus. Kiểm tra cùng các điều kiện loại trừ như `refreshNow`: Secure Input, ứng dụng của chính LeanKeys, `CodeApps`, máy điều khiển từ xa, ứng dụng mật khẩu, `Exclusions`.
2. Chỉ quét `AXTextArea`, `AXTextField`, hoặc phần tử có `AXEditable`/contenteditable. Không quét chữ chỉ để đọc trên trang web.
3. Lấy `AXVisibleCharacterRange`, rồi `AXStringForRange` (không có thì dùng `AXValue`, nhưng chỉ khi dài dưới 20.000 ký tự), giới hạn khoảng 5.000 ký tự quanh vùng đang nhìn thấy.
4. Tách từ (`NSString.enumerateSubstrings(.byWords)`), kiểm tra từng từ bằng `SpellingChecker`.
5. Với mỗi từ sai, lấy `AXBoundsForRange`. Bỏ khung vô lý: rộng hoặc cao bằng 0, nằm ngoài khung phần tử quá một dòng, hoặc nằm ngoài mọi màn hình.
6. Có quá 50 từ sai thì chỉ vẽ 50 từ đầu.
7. **Không gạch từ đang gõ dở ngay tại con trỏ.** Từ đó đã có danh sách ở con trỏ lo. Gạch nó lúc đang gõ dở trông như bị bắt lỗi trước khi gõ xong.

**Vẽ:**
- Một `NSPanel` trong suốt, không viền, `ignoresMouseEvents = true`, không nhận focus, ở mức trên cửa sổ thường và dưới danh sách gợi ý. Panel phủ khung của phần tử, mỗi màn hình một panel.
- Vạch lượn sóng màu đỏ (`systemRed`), dày khoảng 1,5 pt, ngay dưới đáy khung từ.
- Toạ độ AX có gốc ở góc trên bên trái. Đổi sang toạ độ Cocoa như `CandidatePanelController` đang làm.

**Ẩn ngay khi:**
- Có phím bất kỳ (gọi từ `noteKeyEvent`).
- Cuộn chuột (theo dõi `scrollWheel` trên toàn hệ thống).
- Bấm chuột ở chỗ khác.
- Chuyển ứng dụng.
- Ô mất focus.
- Công tắc tắt.

Sau đó vạch được vẽ lại ở lần dừng tay hoặc quét tiếp theo. Trước khi vẽ, so lại khung phần tử: khác lúc quét thì quét lại, không vẽ.

### D. Rê chuột và thay từ

**Rê chuột:**
- Theo dõi `mouseMoved` trên toàn hệ thống (`NSEvent.addGlobalMonitorForEvents`; LeanKeys đã có quyền Trợ năng) và so với các khung từ đang gạch. Không cần hỏi AX khi đang rê.
- Chuột nằm trên một khung từ khoảng 300 ms thì hiện danh sách sửa dưới từ đó. Dùng một `CandidatePanelController` thứ hai, bấm được, có tiêu đề nhỏ là từ sai.
- Chuột rời cả từ lẫn danh sách khoảng 300 ms thì ẩn danh sách.
- Danh sách này không phản ứng với phím. Gõ phím bất kỳ thì nó ẩn cùng vạch đỏ.

**Bấm một dòng để thay từ:**
1. Đọc lại `AXStringForRange` tại vùng chữ của từ. Không còn đúng từ sai thì bỏ, quét lại.
2. Ghi lại vùng chọn hiện tại, tức vị trí con trỏ.
3. Đặt `AXSelectedTextRange` = vùng chữ của từ, rồi đặt `AXSelectedText` = từ sửa.
4. Đọc lại để kiểm tra. Nhiều ô nhập trên web không cho ghi `AXSelectedText`, nhưng vẫn cho đặt vùng chọn. Trường hợp đó, nếu đọc lại thấy vùng chọn đúng là từ sai, thì gõ từ sửa bằng đường gõ phím thường của LeanKeys: gõ chữ thì vùng chọn bị thay. Nếu không đặt được vùng chọn thì chỉ ẩn danh sách và ghi nhật ký gỡ lỗi một dòng không có chữ, kiểu `spell replace=fail role=…`.
5. Đặt con trỏ về chỗ cũ. Nếu con trỏ đứng sau từ vừa thay thì cộng thêm phần chênh độ dài.
6. Gọi `EngineRouter.shared.clear()` hoặc tương đương (`mirror.discard`, `vikey.resetContext`), vì chữ đã đổi mà Vikey không biết.
7. Quét lại.

Từ được bấm thay rồi thì không còn bị gạch. Từ người dùng giữ lại bằng ⌫⌫ (mục B) được ghi vào **danh sách "vừa giữ nguyên"**:
- Chỉ nằm trong bộ nhớ, tối đa 200 từ.
- Xoá khi tắt app hoặc tắt công tắc.
- Không bao giờ ghi ra đĩa.

### E. Cài đặt

- Cài đặt › Chung, ngay dưới "Gợi ý từ": dòng "Gợi ý sửa từ gõ sai", có chú thích nhỏ "Gạch đỏ dưới từ sai; rê chuột hoặc dừng tay để chọn từ đúng".
- Cùng kiểu công tắc `.controlSize(.mini)`.
- Tắt công tắc thì ẩn vạch, ẩn danh sách, gỡ các bộ theo dõi chuột và xoá cache.

### F. Nhật ký gỡ lỗi

Không ghi chữ, chỉ ghi số đếm và thời gian, ví dụ `[spell] scan words=120 wrong=3 ms=6.2 role=AXTextArea`, `[spell] caret wrong=1 rows=3`, `[spell] replace ok`.

## Kiểm thử

**Unit test**, với `SpellingOracle` giả lập:
- Các luật bỏ qua: chữ số, URL, email, IN HOA, chữ hoa giữa từ, `KeepWords`, tên đã học, gõ tắt, "vừa giữ nguyên".
- Thứ tự và kiểu hoa của từ sửa.
- Cách tính `deleteCount` và `insertion` khi từ đứng ngay trước dấu cách hoặc dấu câu.
- `PredictionController` hiện dòng sửa khi "Gợi ý từ" tắt; dòng sửa chờ dừng tay.
- Hàm thuần tách từ cho vạch đỏ, chạy trên chuỗi và vùng chữ.
- Hàm thuần dò chuột trúng khung nào.
- Phép tính vị trí con trỏ sau khi thay.
- Lọc khung vô lý.

**Test với `NSSpellChecker` thật** (bỏ qua nếu máy không có `vi`):
- Các từ ví dụ ở trên bị báo sai và có từ sửa đúng.
- Một câu tiếng Việt đúng, lẫn vài từ tiếng Anh, không bị gạch từ nào.

**`PrivacyDefaultsTests`:**
- `LeanKeys.spelling.enabled` chưa đặt thì là bật.
- Chạy kiểm tra và thay từ không tạo file nào trong thư mục dữ liệu của LeanKeys.
- Dòng nhật ký `[spell]` không chứa chữ của từ.

**Thử trên app thật:** TextEdit, Notes, Safari (textarea), Chrome (textarea, contenteditable), Slack hoặc một app Electron. Trước khi thử, sao lưu `learn*.bin` và clipboard; thử xong thì khôi phục.

## Các quyết định của tôi sau vòng đọc kiểm tra (người dùng duyệt cùng bản này)

- **Khác biệt với từ điển Vikey được chấp nhận.** Vạch đỏ chỉ theo `NSSpellChecker` và các bộ lọc ở mục A. Không hỏi thêm Vikey, vì engine của Vikey chỉ chạy trên luồng phím. Lúc thử app thật, nếu thấy từ đúng mà Vikey tạo ra bị gạch nhiều thì xử lý sau.
- **Ứng dụng có AX chập chờn:**
  - Chỉ gạch khi khung của từng từ nằm gọn trong khung phần tử và có chiều cao hợp lý, bằng khoảng một dòng chữ.
  - Trong một lần quét, nếu quá nửa số khung bị loại thì bỏ hết vạch của lần quét đó, vì như vậy là ứng dụng đó đưa toạ độ sai.
  - Chưa làm danh sách loại trừ theo app. Lúc thử app thật thấy cần thì thêm.
- **Chữ đổi mà khung không đổi:** vạch đã ẩn ngay khi có phím, cuộn hay bấm chuột. Trước khi hiện danh sách rê chuột và trước khi thay từ, đọc lại chữ tại vùng của từ. Không khớp thì bỏ và quét lại.
- **Danh sách "vừa giữ nguyên":** so không phân biệt hoa thường, dùng chung cho mọi ô, chỉ trong bộ nhớ khi app đang chạy. Nó chỉ chứa từ người dùng đã ⌫⌫ để giữ, nên dùng chung không che mất lỗi thật.
- **Tab và Enter khi chỉ có dòng sửa:** theo đúng luật của danh sách hiện có. Enter chỉ nhận khi đã chọn dòng bằng ↓. Tab chỉ nhận khi danh sách đã đứng yên từ 250 ms trở lên.
- **Kiểm tra theo từng âm tiết:** `.byWords` tách tiếng Việt thành âm tiết, và mỗi âm tiết được kiểm tra riêng.
- **Ô không có `AXVisibleCharacterRange`:** quét khoảng 5.000 ký tự quanh con trỏ.
- **Hỗ trợ người mù màu:** không làm trong bản này. Vạch lượn sóng dễ nhận ra theo hình dạng, không chỉ theo màu.

## Để cho người làm quyết định

- Tên class và file cụ thể. Hệ số 300 ms của rê chuột và giới hạn 50 từ, nếu đo thấy cần chỉnh.
- `NSSpellChecker` chạy ở luồng nào (main hay `axQueue`). Chọn sau khi đo, miễn là luồng phím không phải đợi.
- Cách vẽ vạch lượn sóng.

## Đã thử trên app thật (2026-11-29, bản dev 1.17-dev, commit 4d65ac4)

Trước khi thử đã sao lưu `~/Library/Application Support/LeanKeys/*` và clipboard. Thử xong đã khôi phục bản 1.16 và dữ liệu (`cmp` khớp từng file), clipboard không đổi.

**TextEdit (file thử riêng):**
- Gạch đỏ đúng 4 từ sai: `khogn`, `trơif`, `Teh`, `tiêngd`. Vạch nằm sát dưới chữ.
- Không gạch dòng đúng "Ngày mai … team mình review PR của Nguyễn Văn An".
- Một lần quét: `words=25 wrong=4 ms=113.6`. Quét lại sau khi thay: `ms=7.7`.
- Rê chuột lên `khogn` thì danh sách hiện: không, shogun, khoản.
- Bấm "không" thì từ được thay qua Trợ năng (`[spell] replace ok`) và chỉ còn 3 vạch.

**Chưa thử được:**
- Danh sách sửa ở con trỏ khi gõ phím thật.
  - Phím của `agent-desktop press` đi thẳng vào tiến trình đích, không qua LeanKeys.
  - Phím gửi ở mức HID thì rơi vào cửa sổ khác: Antigravity tự lên trước. Tôi đã dừng thử ngay.
- Safari, Chrome, Slack: chưa thử.

**Thấy khi thử:**
- Danh sách rê chuột vẫn in dòng nhắc `↓ chọn · Tab nhận · Esc ẩn`. Danh sách này chỉ nhận chuột, nên dòng nhắc sai.
- TextEdit tự sửa chính tả của macOS đổi `Khogn ` thành `Shogun` lúc gõ dấu cách. Đây là tính năng của macOS, không phải của LeanKeys.

**Lần thử thứ hai** (sau khi rebase lên `origin/main` 9242b81):
- Bộ gõ phím thử giờ chỉ gửi phím khi đúng ứng dụng đích đang ở trước.
- Thử danh sách ở con trỏ trong TextEdit vẫn không được:
  - focus nhảy sang Chrome, rồi sang Điểm Tin Studio, trong lúc thử;
  - chữ gõ thử ra thành `KHOGN` viết hoa.
- Nghĩa là máy đang có người dùng, nên tôi dừng. LeanKeys bỏ qua chữ in hoa toàn bộ, nên không hiện danh sách là đúng luật.
- Đã khôi phục bản 1.16 và dữ liệu (`cmp` khớp từng file), clipboard không đổi.
- **Danh sách sửa ở con trỏ chỉ được kiểm bằng unit test.** Người dùng cần tự thử bằng cách gõ `khogn`, dừng tay, rồi bấm Tab.
