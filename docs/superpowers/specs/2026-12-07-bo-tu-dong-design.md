# Bỏ hẳn tự động hoá, chỉ giữ "Kiểm tra chính tả"

Ngày: 2026-12-07.

Người dùng yêu cầu: "review lại toàn bộ tính năng của ứng dụng và chỉ giữ những gì cần thiết nhất của một bộ gõ chuyên nghiệp". Sau đó người dùng chốt hai điều: "Bỏ hẳn tự động" và chọn "Hướng 2".

## Vì sao

Kim chỉ nam là gõ đúng, nhẹ, gõ được ở mọi ứng dụng, không tự động hoá. Đích là "nhẹ như UniKey".

Hiện app vẫn còn một nhóm tính năng đoán ý hoặc đổi chữ:
- "Tự sửa khi gõ" đang bật sẵn;
- tự chuyển Việt/Anh;
- sửa lỗi bấm đúp phím dấu;
- tự khôi phục tiếng Anh;
- từ giữ nguyên.

Ngoài ra còn nhiều công tắc ít người dùng.

## Đã chốt (người dùng)

- Bỏ mọi tự động hoá.
- Giữ đúng một công tắc **"Kiểm tra chính tả"**, giống UniKey, **bật sẵn**. Bật thì một từ không thể là tiếng Việt sẽ được trả lại phím gốc (`class` ra "class", không ra "clas"). Tắt thì là Telex/VNI thuần: phím nào ra chữ nấy.

## Giữ

- **Gõ:**
  - Kiểu gõ Telex/VNI, Đặt dấu mới/cũ, Gõ W thành Ư, Gõ [ ] thành Ơ Ư (mặc định tắt).
  - **Kiểm tra chính tả** (mới, ở đây).
  - Phím tắt Chuyển Việt/Anh, Đổi từ vừa gõ (⌃⌫).
  - Nhớ Việt/Anh theo từng ứng dụng, Mở LeanKeys khi đăng nhập.
- **Gõ tắt:** chỉ còn bảng gõ tắt, có Nhập và Xuất.
- **Ứng dụng:** giữ nguyên (chỉnh riêng từng app, gõ trong Terminal, gõ trong app điều khiển máy khác).
- **Menu:** Việt/Anh, Telex/VNI, Tắt trong app này, Công cụ chữ (chuyển mã), cập nhật, Cài đặt, Thoát.
- **Giới thiệu:** như hiện tại, thêm dòng "Nhật ký gỡ lỗi" (chuyển từ Nâng cao sang).

## Bỏ

| Tính năng | Sau khi bỏ |
|---|---|
| Tự sửa khi gõ (công tắc chính) | Thay bằng Kiểm tra chính tả |
| Tự chuyển Việt/Anh theo từ (Vikey) | Luôn tắt |
| Sửa lỗi bấm đúp phím dấu | Luôn tắt |
| Tự khôi phục tiếng Anh (Gõ Nhanh, theo từ điển) | Gộp vào Kiểm tra chính tả, xem "Để người làm tự quyết" |
| Từ giữ nguyên (tab Gõ tắt) | Bỏ cả dữ liệu |
| Lõi gõ (Tự động / Gõ Nhanh / Vikey) | Bỏ ô chọn. Telex luôn dùng Vikey, VNI dùng Gõ Nhanh, như mặc định hiện nay |
| Cho phép phụ âm ngoại (z, w, j, f) | Luôn tắt |
| Telex nâng cao (kiểu Laban) | Luôn tắt |
| Phím tắt phụ | Bỏ |
| Âm thanh khi chuyển Việt/Anh | Bỏ |
| Không theo dõi ô tìm kiếm Spotlight/Raycast | Cố định ở "có theo dõi" (giá trị mặc định) |
| Mở lại LeanKeys khi đóng Cài đặt | Cố định ở "không" (giá trị mặc định) |
| Dòng đo tốc độ ở Giới thiệu | Bỏ dòng hiển thị. `KeyLatency` vẫn có thể ghi vào debug log nếu đang dùng ở đó |
| Tab Nâng cao | Bỏ. Cửa sổ còn 4 tab: Gõ · Gõ tắt · Ứng dụng · Giới thiệu |

## Quyết định của Claude (người dùng có thể sửa)

- **Giữ ⌃⌫ Đổi từ vừa gõ.** Người dùng tự bấm nên không phải tự động hoá, và đây là "chất riêng". Phải chạy được cả khi Kiểm tra chính tả tắt. Hiện nó bị khoá sau `autoFix`; khoá này phải bỏ.
- **Giữ Gõ [ ] thành Ơ Ư.** UniKey có tính năng này; mặc định tắt.
- **Chuyển dữ liệu cũ:**
  - Giá trị `LeanKeys.autoFix` cũ thành giá trị đầu của Kiểm tra chính tả.
  - Các khoá của tính năng đã bỏ bị bỏ qua, và engine luôn nhận giá trị cố định ở bảng trên.
  - Người từng chọn lõi "Gõ Nhanh" cho Telex sẽ về Vikey.
- **Từ giữ nguyên:** xoá tệp lưu và khoá Keychain của nó ở lần chạy đầu sau khi cập nhật, bằng cơ chế dọn dữ liệu cũ đã có (`LeftoverLearnedData`).
- **Không đụng** tới `core/`, `vendor/vikey/` hay các file upstream. Mọi sửa đổi đi qua LeanKeysKit hoặc các khối `LEANKEYS-HOOK` đã có.

## Phương án đã cân nhắc

1. Bỏ sạch, Telex thuần: người dùng không chọn, vì gõ lẫn Anh–Việt sẽ cực hơn.
2. Bỏ tự động hoá, giữ Kiểm tra chính tả: **người dùng chọn**.
3. Giữ như cũ, chỉ ẩn bớt: trái kim chỉ nam.

## Để người làm tự quyết

- Với Vikey (Telex), Kiểm tra chính tả bằng `lk_vikey_set_restore_wrong_spelling` (bật khi công tắc bật), đồng thời tắt double-key fix, auto switch và các bộ lọc của từ giữ nguyên. Hiện `setPureTelex` bật và tắt chung các thứ này, nên cần tách ra.
- Với Gõ Nhanh (VNI), Kiểm tra chính tả bằng `ime_english_auto_restore`, nếu đó là cách gần nhất để "trả lại phím gốc khi từ không phải tiếng Việt". Nếu thử thấy nó đổi cả những từ tiếng Việt hợp lệ thì để tắt và ghi lại lý do.
- Chỉ cần so trước và sau bằng test đơn vị (`mixbench --end return` nếu tiện), **không** chạy webbench hay gõ thử trên máy người dùng.
- Xoá code và test của những tính năng đã bỏ (AutoFixSection, EngineSettingsSection, các phần ở StatusCard...), không chỉ ẩn đi.
