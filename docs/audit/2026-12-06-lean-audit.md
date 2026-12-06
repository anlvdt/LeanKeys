# Đánh giá LeanKeys theo kim chỉ nam — 2026-12-06

Kim chỉ nam: chính xác, nhanh, tương thích, không tự động hoá.

- Nhánh: `claude/lean-audit-2026-12-06`, cắt từ `claude/review-recent-changes-8c98e1` (PR #8). PR anlvdt/LeanKeys#9.
- Máy đo: Apple Silicon, macOS 26.7.1.

## 1. Số đo trước và sau

| Mục | Trước (2c645fc) | Sau | Cách đo |
|---|---|---|---|
| Kích thước file thực thi (universal) | 26,8 MB | 15,7 MB | `ls -l` |
| Kích thước bundle | 26 MB | 16 MB | `du -sh` |
| Lát arm64 | 13,4 MB | 7,8 MB | `lipo -thin` |
| `__LLVM_COV` / `__llvm_prf_*` | 278 KB + 342 KB | 0 | `size -m` |
| `__LINKEDIT` (arm64) | 5,6 MB | 0,87 MB | `size -m` |
| `Set` dựng trong `isBreakKey` | 271 ns và 1 lần cấp phát mỗi phím | 30 ns, không cấp phát | micro-bench `-O`, 1 triệu phím |
| `swift test` | 569 test, 3 bỏ qua | 570 test, 3 bỏ qua, 0 lỗi | |
| `sync/check-divergence.sh v1.0.165` | exit 0 | exit 0 | |
| `tests/build/test_signing_identity.sh`, `tests/sync/test_release.sh` | | 10/10, 18/18 pass | |

Bộ nhớ khi chạy nền đo trên bản mới vừa cài vào `/Applications`:

- 6 giây sau khi mở: physical footprint 18,7 MB, CPU khởi động 0,41 s.
- Sau khi gõ 69 phím trong TextEdit và mở menu thanh menu: 26,5 MB, CPU tổng 0,97 s.
- Khi rảnh, `top` cho 0,0 % CPU. Watchdog 2 s chỉ gọi `IsSecureEventInputEnabled` và kiểm tra tap; `CGWindowList` chỉ chạy khi AssistiveControl đang mở.

So A/B bằng `LEANKEYS_SNAPSHOT_DIR` (dựng Cài đặt offscreen rồi thoát, không bật event tap), 3 lần mỗi bản, đo bằng `/usr/bin/time -l`:

| | Thời gian thực | CPU user | RSS tối đa |
|---|---|---|---|
| Trước | 11,6–12,8 s | 1,86–1,89 s | 343–344 MB |
| Sau | 11,5–12,3 s | 1,84–1,87 s | 340–344 MB |

- Không có khác biệt đáng kể, vì việc dựng SwiftUI chiếm gần hết thời gian.
- Phép đo này không chạy `MenuBarController`, nên không phản ánh thay đổi ở mục 2.5.
- Phép đo này xác nhận bản đã `strip -x` vẫn dựng đủ 17 ảnh Cài đặt.
- 15 ảnh giống hệt từng byte. Hai ảnh About khác ở mức byte nhưng nhìn bằng mắt thì giống nhau.

### Đo trên máy thật (người dùng cho phép, 2026-12-06)

**Khởi động lạnh.** Mở bằng `open -a`, đo sau 6 giây; chạy xen kẽ, mỗi bản 4 lần; debug log tắt.

| | Physical footprint | CPU lúc khởi động |
|---|---|---|
| Trước (2c645fc) | 19,0–20,0 MB (trung bình 19,5) | 0,20–0,25 s |
| Sau | 17,9–18,2 MB (trung bình 18,1) | 0,18–0,19 s |

Bản sau ít hơn khoảng 1,4 MB bộ nhớ và khoảng 10 % CPU lúc khởi động. (Con số 0,41 s ghi ở trên là lần mở ngay sau khi cài, khi cache chưa nóng.)

**Độ trễ mỗi phím.** Lấy từ dòng `perf: key ms=` của debug log, có `debug.keep`.
- Gõ 138 phím Telex giả lập ở mức HID, nhịp 60 ms, flags luôn bằng 0.
- Ngừng 400 ms trước mỗi từ, nên phím đầu mỗi từ luôn trượt bộ đệm 200 ms.
- Số đo gồm cả thời gian tiêm chữ, kể cả các khoảng chờ cố ý giữa backspace và chữ.

| Ứng dụng | Bản | Phím sau lúc ngừng (n=24) p50 / p90 | Phím trong từ (n=114) p50 / p90 |
|---|---|---|---|
| TextEdit | Trước | 1,97 / 3,43 ms | 0,37 / 11,8 ms |
| TextEdit | Sau (2 lượt) | 2,99–3,25 / 3,74–4,35 ms | 0,38–0,39 / 12,9–13,1 ms |
| Chrome (textarea) | Trước | 2,06 / 3,77 ms | 0,43 / 14,1 ms |
| Chrome (textarea) | Sau (2 lượt) | 1,68–1,91 / 2,31–5,15 ms | 0,34–0,36 / 13,9–14,0 ms |
| Terminal | Cả hai | không có phím nào qua engine (đúng ruling R22: terminal không bật tiếng Việt thì phím đi thẳng) | |

Đọc số:
- **Phím đầu sau lúc ngừng chậm hơn phím trong từ khoảng 1,5–3 ms (p50).** Đó là chi phí AX IPC khi bộ đệm 200 ms hết hạn, nay đã đo thật. Đây là cơ sở cho quyết định ở mục 4.1.
- **p90 của phím trong từ, khoảng 12–14 ms, gần như toàn bộ là khoảng chờ cố ý khi tiêm** (backspace rồi chữ, theo `InjectionTuning`), không phải thời gian xử lý.
- **Ở mức ms, trước và sau khác nhau trong ngưỡng nhiễu.** Chrome p50 trong từ giảm từ 0,43 xuống khoảng 0,35 ms, nhưng chỉ có một lượt "trước", nên chưa đủ để kết luận. Bỏ coverage và bỏ `Set` mỗi phím tiết kiệm cỡ µs, nhỏ hơn độ phân giải của phép đo này.
- Chữ gõ ra đúng trên TextEdit và Chrome. Không bật Spotlight. Không tạo file học (`~/Library/Application Support/LeanKeys` không tồn tại trước cũng như sau).

Sau khi đo: đã gỡ `debug.log` và `debug.keep`, mở lại bản mới trong `/Applications`.

## 2. Danh sách vấn đề, xếp theo mức ảnh hưởng

| # | Vấn đề | Ảnh hưởng | Trạng thái |
|---|---|---|---|
| 1 | Bản Release được biên dịch kèm đo coverage (`-profile-generate -profile-coverage-mapping`) cho cả GoNhanh lẫn LeanKeysKit. Nguyên nhân là test plan tự tạo của scheme. Hệ quả: mỗi hàm trên đường gõ phím đều tăng một bộ đếm; binary to thêm khoảng 620 KB mỗi kiến trúc. | Nhanh, kích thước | **Đã sửa** (`build.sh`) |
| 2 | Binary chưa strip, mang 5,6 MB ký hiệu cục bộ mỗi kiến trúc | Kích thước, thời gian nạp | **Đã sửa** (`strip -x` trước khi ký) |
| 3 | `detectMethod` có TTL 200 ms. Sau mỗi lần ngừng gõ quá 200 ms, phím đầu tiên chạy AX IPC đồng bộ trên luồng event tap (`AXFocusedUIElement`, role, có thể cả DOM class và kiểm tra ô mật khẩu). Theo comment cạnh `axSystemWideBounded` (chưa đo trên máy này), mỗi lượt khoảng 1–5 ms, tối đa 100 ms (timeout). Bộ đệm đã được xoá khi click chuột, chuyển app, Tab, Return, ⌘+phím và khi Spotlight/Raycast nhận focus. | Nhanh (độ trễ đuôi) | **Cần người dùng quyết** (mục 4) |
| 4 | `isBreakKey` và `keyboardCallback` dựng `Set` literal ngay trong hàm, tức mỗi phím cấp phát heap | Nhanh | **Đã sửa** |
| 5 | `MenuBarController.setupMenu` dựng menu cũ của Gõ Nhanh (có header SwiftUI `MenuBarToggle`) mỗi lần mở app, nhưng không bao giờ hiển thị | Khởi động, bộ nhớ | **Đã sửa**, chưa có số đo riêng |
| 6 | `EngineRouter` dựng `AutoCapitalizer` (nạp luật tên riêng) ngay khi Vikey khởi động, kể cả khi tính năng đang tắt. Mỗi lần ngắt từ còn quét cả cụm từ. | Nhanh (mỗi từ), khởi động | **Đã sửa**; có test `testCapitalizerBuiltOnlyWhileAutoCapitalizeIsOn`; chưa có số đo riêng |
| 7 | Các tính năng tự động/học vẫn nằm trên đường nóng, chỉ đang tắt sẵn: UndoLearning (⌫⌫ học luật), LearnedNames, AutoCapitalizer, StrayEnterFilter, TextMirror (cập nhật mỗi phím) | Không tự động hoá, nhanh | **Cần người dùng quyết** (mục 4) |
| 8 | Comment còn nhắc PhraseLearner (đã gỡ) trong `LearnStore`, `Exclusions` | Code sạch | **Đã sửa** |
| 9 | `isDiscordFocusedContext` gọi `lowercased()` mỗi lần Enter | Rất nhỏ | Để nguyên |
| 10 | Mỗi phím `processKey` dựng `[Character]` bằng `compactMap` | Nhỏ | Để nguyên: muốn bỏ phải đổi API, lợi ích dưới µs |

## 3. Những gì đã sửa

**`6692b40` Build:**
- Thêm `CLANG_COVERAGE_MAPPING=NO CLANG_ENABLE_CODE_COVERAGE=NO` vào lệnh `xcodebuild`.
- Thêm `strip -x` trước bước ký.
- Đã kiểm:
  - log build ghi "Signing self-signed";
  - `codesign --verify --deep --strict` OK;
  - designated requirement vẫn là `certificate leaf = H"c5f2…ae7c"`, nên quyền Trợ năng được giữ;
  - hardened runtime vẫn bật (`flags=0x10000(runtime)`).

**`f2b2c39` Đường nóng:**
- Bốn `Set` (`standardBreakKeys`, `numberKeys`, `navigationKeys`, `restorePassthroughKeys`) chuyển ra phạm vi file và có hook `engine-dispatch`.
- `AutoCapitalizer` chỉ được dựng khi tính năng bật.
- Bỏ dựng menu cũ (hook `menubar-popover`).

**Đã chạy thử:**
- Cài vào `/Applications` bằng lệnh cài chuẩn, rồi gõ Telex qua phím HID giả lập (flags luôn bằng 0, nhịp 60 ms) vào TextEdit.
- Kết quả: "Tiếng việt có dấu nhanh và chính xác trong mọi úng dụng" khớp với đầu vào.
- Không mở Spotlight.
- Không tạo file học nào trong `~/Library/Application Support/LeanKeys`.
- Icon thanh menu hiển thị chữ V đặc.

## 4. Người dùng đã quyết (2026-12-06)

1. **Bộ đệm nhận diện app: bỏ hạn 200 ms, hết hạn theo sự kiện focus (hướng c).**
   - `FrontmostFocusWatcher` (RustBridge.swift) gắn AXObserver vào app đang đứng trước (`AXFocusedUIElementChanged`, `AXFocusedWindowChanged`), đổi theo mỗi lần chuyển app. Mỗi sự kiện gọi `DetectionCache.expire()`.
   - Bộ đệm giữ một cờ hợp lệ thay cho mốc thời gian. Click, Tab, Return, ⌘+phím, chuyển app và Spotlight/Raycast vẫn xoá bộ đệm như trước.
   - Hạn 200 ms cũ chỉ còn cho app mà macOS từ chối đăng ký observer.
   - **Giới hạn:** việc đăng ký thành công với gần như mọi app, kể cả app không bao giờ phát sự kiện focus (vẽ giao diện riêng, Qt, Java, vài terminal). Trong các app đó, bộ đệm, gồm cả kết quả kiểm tra ô mật khẩu của `detectMethod`, chỉ hết hạn khi click, Tab, Return, ⌘+phím hoặc chuyển app.
     - Trước đây, nếu focus đổi theo đường khác, bộ đệm cũ tối đa 200 ms.
     - Người dùng đã chọn có lưới an toàn: khi sự kiện focus đang chạy, bộ đệm còn hết hạn sau 3 s (`DetectionCache.liveTTL`). Vì vậy trong các app trên, kết quả cũ, kể cả kết quả kiểm tra ô mật khẩu, giữ tối đa 3 s.
     - Lần đo phím đầu ở bảng dưới dùng khoảng ngừng 400 ms, ngắn hơn 3 s, nên các số đó không đổi. Sau một lần ngừng quá 3 s, phím đầu lại tốn một lượt AX khoảng 2 ms.
   - Đã kiểm trước khi làm, bằng một probe AX:
     - Chrome báo đủ 6/6 lần JS `focus()` chuyển giữa input, input và textarea.
     - VS Code (Electron) báo mỗi lần đổi editor.
   - Đo trên máy thật (gõ có nhịp 60 ms, ngừng 400 ms trước mỗi từ, 24 phím đầu từ / 114 phím trong từ):

     | Phím ngay sau lúc ngừng, p50 / p90 | TTL 200 ms | Theo sự kiện focus |
     |---|---|---|
     | TextEdit | 1,957 / 2,632 ms | 0,223 / 0,290 ms |
     | Chrome (textarea) | 1,643 / 2,397 ms | 0,246 / 0,352 ms |

     Phím đầu từ giờ nhanh ngang phím trong từ (p50 0,27 ms).
     - Cột "TTL 200 ms" là bản build của giai đoạn 2, chưa gỡ tính năng học, nên hai cột khác nhau ở nhiều chỗ chứ không chỉ TTL.
     - p50 phím trong từ của hai bản gần bằng nhau (0,30 và 0,27 ms), nên gần như toàn bộ chênh lệch ở phím đầu từ đến từ AX IPC.
   - Gõ đúng:
     - TextEdit cho kết quả giống hệt bản cũ.
     - Trang Chrome có JS tự chuyển focus mỗi 2 s, gõ sáu từ vào ba ô: cả sáu đúng, đúng ô.
2. **Gỡ các tính năng học (commit `b69dc8f`):**
   - Đã gỡ:
     - UndoLearning (luật ⌫⌫);
     - LearnedNames;
     - AutoCapitalizer và ProperNounRules;
     - StrayEnterFilter và FocusedField (Enter không còn hỏi AX);
     - LearnContextReader;
     - các test của chúng;
     - `tools/capbench`.
   - Thẻ "Tự động" (`AutoFixSection`) giờ chỉ còn ba công tắc: "Tự sửa khi gõ", "Tự chuyển Việt/Anh" và "Sửa lỗi bấm đúp phím dấu".
   - "Từ giữ nguyên" (người dùng tự nhập) vẫn còn, do `VikeyFixes` và `PinnedWordBook` lo.
   - `undo-rules.bin`:
     - Dữ liệu cũ đã học (luật, danh sách chặn) được đọc như JSON thô và ghi lại nguyên vẹn khi lưu từ ghim, nên nâng cấp không xoá dữ liệu của ai.
     - Muốn xoá hẳn dữ liệu cũ thì xoá tệp đó.
     - Tệp không đọc được thì không bị ghi đè (R16).
   - `ProperNouns.json` chỉ còn ba danh sách họ, tên đệm và tên mà Caps Lock dùng (1,7 KB).
   - `swift test`: 416 test, 3 bỏ qua, 0 lỗi. Trước khi gỡ là 570 test.
3. ~~Bỏ lát x86_64~~: người dùng chốt **giữ bản Intel**.

## 5. Chưa kiểm được

- **Cài đặt có giữ lại bộ nhớ sau khi đóng không.** Định thử mở/đóng 5 lần, nhưng `agent-desktop` không mở được menu gốc của LeanKeys. Đọc code thì `settingsWindow` được đặt `nil` khi đóng và `isReleasedWhenClosed = false`.
- **Gõ thử trên app Electron và ô Spotlight.** Đã thử TextEdit, Chrome và Terminal (Terminal để phím đi thẳng). Với Electron mới chỉ kiểm rằng sự kiện focus có tới, chưa gõ thử.
- **"Sửa lỗi bấm đúp phím dấu" chỉ chạy khi bật "Tự chuyển Việt/Anh".**
  - Máy này tắt Tự chuyển, nên `hocjj⌫` ra "hoc". Tạm bật lên thì ra "Học", sau đó đã trả cài đặt về như cũ.
  - Nguyên nhân: điều kiện (d) của `repairDoubleKey` cần từ bị chuyển sang tiếng Anh, hoặc từ trước phím đúp toàn ASCII; "học" không phải ASCII.
  - Thẻ "Tự động" vẽ hai công tắc như độc lập, và dòng phụ hứa `hocjj⌫ → học`. Có từ trước đợt này, chưa sửa.
- **⌃⌫ (chuyển từ vừa gõ) cho kết quả không đều trong app thật.**
  - `cos` rồi ⌃⌫ khi thì thành "cos", khi thì giữ "có", tuỳ nhịp gõ. Khi đổi được thì từ kế tiếp lại ra Telex thô.
  - Bản trước và bản sau giống nhau, nên đây không phải lỗi mới. Chưa điều tra.
- **Từ ghim giữ nguyên chưa thử trong app thật**, mới có unit test (`PinnedWordBookTests`, bộ lọc của `VikeyFixes`).
- **`ddi` đầu dòng sau Return trong TextEdit ra "Ddi"**: `dd` không thành `đ`. Chữ hoa có lẽ do TextEdit tự viết hoa. Bản trước và bản sau giống nhau, chưa rõ nguyên nhân.
- `EngineRouter.setAutoCapitalize` chỉ lưu giá trị, không ai đọc. Đã như vậy từ trước đợt này. Công tắc "Tự viết hoa đầu câu" chỉ hiện với engine Gõ Nhanh, nên dưới Vikey không có công tắc chết.
- **Thư mục defaults `LeanKeys.preview.<UUID>` sót lại** (khoảng 50 cái) do preview/test cũ tạo. Vô hại, chưa dọn.
