# Nhận diện mới: chữ e mũ lá, khung mảnh, "nhẹ như không"

Ngày: 2026-12-07. Người dùng chọn bộ **E + 3 + S1** từ trang mẫu `.superpowers/branding/mau-nhan-dien.html`.

## Vì sao

Kim chỉ nam từ 2026-12-05: gõ đúng, nhẹ, gõ được ở mọi ứng dụng, riêng tư; đích là "nhẹ như UniKey".
Bộ cũ (phím sáng với chữ ê xanh đậm, icon thanh menu tô đặc khi gõ Việt) không nói lên chữ "nhẹ".

## Đã chốt

- **Icon app và logo (E):** chữ "e" màu xanh lá đậm (#15803D), dấu mũ thay bằng một chiếc lá xanh lá (#22C55E) có gân sáng, đặt trên nền squircle xanh bạc hà nhạt (#F0FDF4 chuyển sang #DCFCE7).
- **Icon thanh menu (3):**
  - Luôn là khung viền mảnh, không tô đặc.
  - Gõ Việt: chữ V đậm, khung rõ.
  - Gõ Anh: chữ E nét vừa, cả khung lẫn chữ mờ (khoảng 55%).
  - Icon khoá (Secure Input) dùng cùng khung đó.
- **Slogan (S1):** "Gõ tiếng Việt nhẹ như không."

## Phạm vi

- `leankeys/Branding/make-icon.swift`: vẽ icon mới. Script này sinh ra AppIcon.icns, `assets/leankeys-logo.png`, AppIcon.appiconset và AppLogo.imageset; chạy lại script để có các file ảnh.
- `leankeys/LeanKeysKit/UI/MenuBarStatusIcon.swift`: kiểu khung mảnh. Sửa luôn test và snapshot liên quan.
- `platforms/macos/AppMetadata.swift`: đổi `tagline`. Màn hình chào và trang Giới thiệu tự đọc giá trị này.
- `.github/README.md`: dòng mô tả dưới logo (đã trỏ sẵn tới `assets/leankeys-logo.png`).

## Không làm

- Không đổi màu nhấn của giao diện app: vẫn theo màu nhấn của hệ thống. Màu xanh lá chỉ dùng cho icon và logo. *(Quyết định của Claude.)*
- Không động tới `README.md` và `assets/logo.png` của Gõ Nhanh (file upstream).
- Không phát hành trong bước này. Cài vào /Applications và phát hành chỉ làm khi người dùng bảo.

## Phương án đã cân nhắc

- E + 3 + S1 (người dùng chọn).
- B + 3 + S1: giữ ê xanh dương nét mảnh (Claude gợi ý).
- C + 4 + S2: chỉ dấu mũ, đổi mạnh tay.

## Để người làm tự quyết

- **Cỡ nhỏ (16 và 32 pt):** vẽ riêng như bản 63f499f. Lá to hơn, bỏ gân, nét chữ e đậm hơn, nền phủ kín canvas, không đổ bóng. Tiêu chí: nhìn ra chiếc lá ở 16 pt.
- **Icon thanh menu:**
  - Giữ cỡ 25 × 18 để thanh menu không bị xô lệch.
  - Nét khung khoảng 1 pt, có thể lên 1.1 nếu ảnh @1x bị nhoè.
  - Vẫn là template image, nên tự đổi màu theo nền sáng hoặc tối.
