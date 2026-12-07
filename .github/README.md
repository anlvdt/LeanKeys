<h1 align="center">
  <img src="../assets/leankeys-logo.png" alt="Biểu tượng LeanKeys" width="128" height="128"><br>
  LeanKeys
</h1>

<p align="center">
  <strong>Gõ tiếng Việt như viết lên bảng.</strong><br>
  Bộ gõ Telex và VNI cho macOS: gõ đúng, gõ được ở mọi ứng dụng.<br>
  Không tự đổi chữ sau lưng bạn, không chạy gì khi bạn không gõ, không gửi chữ bạn gõ đi đâu.
</p>

<p align="center">
  <a href="https://github.com/anlvdt/LeanKeys/releases/latest"><img src="https://img.shields.io/github/v/release/anlvdt/LeanKeys?label=T%E1%BA%A3i%20v%E1%BB%81" alt="Bản mới nhất"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20%C2%B7%20Apple%20Silicon%20%26%20Intel-000000?logo=apple&logoColor=white" alt="macOS 13 trở lên">
  <img src="https://img.shields.io/badge/Telex%20%C2%B7%20VNI-c%C3%B3-2E6B52" alt="Telex và VNI">
  <img src="https://img.shields.io/badge/Gi%E1%BA%A5y%20ph%C3%A9p-GPL--3.0-5B3FA0" alt="Giấy phép GPL-3.0">
</p>

---

## LeanKeys là gì

LeanKeys là bộ gõ tiếng Việt chạy trên thanh menu của macOS. Nó dùng lại hai lõi gõ đã được kiểm chứng (Vikey và Gõ Nhanh) và viết lại toàn bộ phần chạy trên macOS với ba mục tiêu:

1. **Gõ đúng.** Phím ra đúng Telex hay VNI bạn gõ. LeanKeys không tự đổi chữ: không tự chuyển Việt/Anh, không tự viết hoa, không tự sửa phím.
2. **Nhẹ.** Không chạy gì khi bạn không gõ. Mỗi phím đi qua LeanKeys gần như không chậm thêm.
3. **Gõ được ở mọi nơi.** Trình duyệt, app Electron, trình soạn mã, terminal, Office, ô tìm kiếm Spotlight. Mỗi loại app có cách chèn chữ riêng đã được đo.

LeanKeys **không có** gợi ý từ, gạch đỏ dưới chữ, thanh chọn từ chiếm phím `Tab`, `↓`, `Esc`, hay tính năng học từ những gì bạn gõ.

### Ô thì đội mũ

Biểu tượng của LeanKeys lấy từ bài học vỡ lòng: *“O tròn như quả trứng gà, Ô thì đội mũ, Ơ thì thêm râu”*. Icon là một bảng con, chữ O viết phấn đội chiếc mũ phấn vàng. Trên thanh menu, LeanKeys là một bảng con nhỏ:

| Thanh menu | Nghĩa |
|---|---|
| Bảng đặc, chữ **V** | Đang gõ tiếng Việt |
| Khung mảnh, chữ **E** mờ | Đang gõ tiếng Anh |
| Bảng đặc, ổ khoá | macOS đang khoá phím (ô mật khẩu), LeanKeys tạm dừng |

<p align="center">
  <img src="../docs/ui/menubar-icons.png" alt="Biểu tượng LeanKeys trên thanh menu sáng và tối: V đặc, E mờ, ổ khoá" width="420">
</p>

## Giao diện

Bấm biểu tượng trên thanh menu để đổi Việt/Anh, Telex/VNI, hay mở **Cài đặt**. Cài đặt chỉ có bốn tab, mỗi dòng một việc:

<table>
  <tr>
    <td align="center" width="50%"><img src="../docs/ui/settings-window-0-light.png" alt="Tab Gõ: kiểu gõ, đặt dấu, kiểm tra chính tả, phím tắt" width="400"><br><b>Gõ</b>: kiểu gõ, đặt dấu, kiểm tra chính tả, phím tắt</td>
    <td align="center" width="50%"><img src="../docs/ui/settings-window-2-light.png" alt="Tab Ứng dụng: tuỳ chỉnh theo ứng dụng, Terminal, điều khiển máy khác" width="400"><br><b>Ứng dụng</b>: chỉnh riêng cho app bị mất dấu, Terminal, điều khiển máy khác</td>
  </tr>
  <tr>
    <td align="center"><img src="../docs/ui/settings-window-1-light.png" alt="Tab Gõ tắt: thêm, nhập, xuất từ viết tắt" width="400"><br><b>Gõ tắt</b>: <code>vn</code> → <code>Việt Nam</code>, nhập và xuất được</td>
    <td align="center"><img src="../docs/ui/settings-window-3-light.png" alt="Tab Giới thiệu: phiên bản, kiểm tra cập nhật, ghi công" width="400"><br><b>Giới thiệu</b>: phiên bản, kiểm tra cập nhật, báo lỗi, ghi công</td>
  </tr>
</table>

## Nhẹ đến mức nào

Đo trên máy của người phát triển (MacBook Apple Silicon, macOS 26), bản 1.19:

| | Kết quả |
|---|---|
| Độ trễ thêm vào mỗi phím thường | khoảng 0,03 ms (trung vị 1,14 ms khi bật LeanKeys, 1,11 ms khi tắt) |
| Chèn chữ mỗi lần thêm dấu | 1,6 ms trong app Claude, 1,8 ms trong ô soạn thảo của Chrome |
| Bộ nhớ khi rảnh | 18,7 MB |
| CPU khi rảnh | 0 %, không tự thức dậy lần nào |

LeanKeys chặn phím trên một luồng riêng có ưu tiên cao, nên cửa sổ Cài đặt hay các app khác bận cũng không làm phím chậm theo. Từ 1.19, LeanKeys không còn bắt các app Electron (Claude, Slack, Discord…) bật chế độ trợ năng đầy đủ, vốn làm mỗi phím gõ trong các app đó nặng đi thấy rõ.

## Tính năng

### Gõ

- **Telex và VNI**, đặt dấu kiểu mới (`oà`, `uý`) hoặc kiểu cũ (`òa`, `úy`).
- **`W` thành `Ư`** và **`[` `]` thành `Ơ` `Ư`**, tuỳ chọn.
- **Kiểm tra chính tả** như UniKey, bật sẵn: khi từ vừa gõ không thể là tiếng Việt, LeanKeys trả lại đúng phím bạn đã gõ (`push` vẫn là `push`). Tắt đi thì mọi phím đều theo Telex hay VNI.
- **`⌃⌫` đổi từ vừa gõ** giữa tiếng Việt và phím gốc (`cos` ⇄ `có`, `beer` ⇄ `bể`), giữ nguyên dấu câu và khoảng trắng phía sau.
- **Địa danh Tây Nguyên**: gõ đúng *Đắk Lắk*, *Krông Búk*, *Cư M'gar*, kể cả khi gõ dấu sau chữ `k`.
- **Bảng gõ tắt**: `vn` → `Việt Nam`, `VN` → `VIỆT NAM`, nhập và xuất được.

### Theo từng ứng dụng

- **Nhớ Việt/Anh theo từng ứng dụng**: chuyển sang Terminal thì về tiếng Anh, quay lại Zalo thì về tiếng Việt.
- **Cài đặt riêng cho từng app**: bật/tắt tiếng Việt, đổi cách chèn chữ hoặc độ trễ khi một app bị mất dấu. Có cả chế độ dán qua bộ nhớ tạm cho những ô soạn thảo khó tính.
- **Bàn phím không phải US**: AZERTY, QWERTZ, Dvorak, Colemak.
- **Máy tính từ xa**: tách riêng hai trường hợp, khi bạn điều khiển máy khác và khi máy khác điều khiển máy này.
- **Phát hiện xung đột**: báo khi macOS đang bật tự sửa chính tả, gợi ý văn bản nội tuyến, hay bộ gõ tiếng Việt có sẵn của Apple.

### Công cụ chữ và Chuyển mã

Chỉ chạy khi bạn mở từ thanh menu, không theo dõi bộ nhớ tạm hay chạy nền.

- **Công cụ chữ**: chép đoạn chữ, chọn một thao tác, rồi dán. Có bỏ dấu, viết HOA, viết thường, viết hoa đầu câu, viết Hoa Mỗi Từ, và chuyển bảng mã có tự nhận bảng mã nguồn. Hoàn tác được bằng một lần bấm.
- **Bảng mã cũ** (hai chiều với Unicode, bảng chuyển lấy từ UniKey): TCVN3 (ABC), VNI Windows, VNI Mac, VIQR, Unicode tổ hợp, CP 1258, VISCII, VPS, BK HCM 1 và 2, Vietware F và X, ISC, thực thể HTML, `\u`. Giữ đậm, nghiêng, cỡ chữ, và đổi phông `.VnTime`, `VNI-Times` sang `Times New Roman`.
- **Chuyển mã**: kéo thả tệp Word (`.docx`, `.doc`), Excel (`.xlsx`), PowerPoint (`.pptx`), RTF, ODT, PDF (có nhận chữ ngay trên máy cho PDF scan), TXT, CSV, HTML. Luôn ghi ra tệp mới, không sửa tệp gốc.

## Quyền riêng tư

- **Không thu thập gì.** Không có số liệu sử dụng, không gọi máy chủ nào ngoài việc kiểm tra bản mới trên GitHub.
- **Ô mật khẩu đi thẳng.** Ô mật khẩu được macOS bảo vệ bằng Secure Input, LeanKeys không thấy phím trong đó. Trình quản lý mật khẩu (1Password, Bitwarden, KeePassXC, Mật khẩu của Apple) và các ô mã OTP cũng được cho phím đi thẳng.
- **Terminal và máy tính từ xa đi thẳng mặc định**, để `sudo`, `ssh` hay mật khẩu ở máy khác không bị đổi chữ, cho tới khi bạn bật riêng cho app đó.
- **Nhật ký gỡ lỗi** chỉ ghi khi bạn bật, chỉ ghi loại phím, độ dài và thời gian, không bao giờ ghi chữ bạn gõ. Tệp nằm ở `~/Library/Logs/LeanKeys/debug.log`, chỉ bạn đọc được, và tự tắt sau 24 giờ.

## Cài đặt

1. Tải `LeanKeys-x.y.dmg` mới nhất ở trang [Releases](https://github.com/anlvdt/LeanKeys/releases), mở ra và kéo **LeanKeys** vào **Applications**.
2. LeanKeys chưa được Apple công chứng, nên lần đầu cần gỡ cờ cách ly:

   ```sh
   xattr -cr /Applications/LeanKeys.app
   ```

3. Mở **LeanKeys**, bấm **Cấp quyền Trợ năng**, rồi bật **LeanKeys** trong **Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Trợ năng**. LeanKeys tự mở lại và gõ được ngay.

Sau đó LeanKeys tự cập nhật khi có bản mới. Bản mới ký cùng chứng chỉ nên không phải cấp lại quyền Trợ năng.

> Đừng chạy LeanKeys cùng lúc với một bộ gõ tiếng Việt khác (Gõ Nhanh, Vikey, OpenKey, EVKey, hay bộ gõ tiếng Việt của Apple). LeanKeys sẽ báo nếu thấy xung đột.

## Kiến trúc

LeanKeys không tự viết lại phần ghép dấu tiếng Việt: đặt dấu đúng cho mọi trường hợp cần hàng chục nghìn từ đã kiểm chứng. Nó chia làm hai tầng.

**Tầng lõi gõ (dùng lại, có sửa):**

- **Vikey** (C++, `vendor/vikey`, dòng OpenKey) là lõi mặc định cho Telex. Mã gốc giữ nguyên, LeanKeys bọc lại trong `VikeyEngine.swift` và luôn tắt tự chuyển Việt/Anh.
- **Gõ Nhanh** (Rust, `core/`) dùng cho VNI, và gõ Telex thay Vikey nếu Vikey không khởi động được. LeanKeys sửa trực tiếp trong các khối đánh dấu `LEANKEYS-HOOK`: bỏ cấp phát bộ nhớ ở mỗi phím, thêm hàm gọi không cấp phát `ime_key_into`, và sửa 78 trường hợp thoát phím lặp sai (`chooosing` → `choosing`), vẫn đúng 100 % trên 30.337 từ Telex và VNI chuẩn.

**Tầng macOS (viết mới cho LeanKeys, gói `LeanKeysKit` trong `leankeys/`):**

- Luồng chặn phím riêng, tự dựng lại khi máy ngủ, thức hay mở khoá.
- `AppCompatibilityRegistry`: một nơi duy nhất quyết định cách chèn chữ cho từng loại app.
- `AXCircuitBreaker`: ngừng hỏi Trợ năng một app khi app đó trả lời chậm, để phím không phải chờ.
- `LayoutKeyMapper`: đọc đúng phím trên bàn phím không phải US.
- Nhật ký gỡ lỗi ghi bất đồng bộ, bộ phát hiện xung đột với macOS.

Mọi chỗ sửa trong mã gốc của Gõ Nhanh đều có dấu `LEANKEYS-HOOK` và được `sync/check-divergence.sh` kiểm tra, để LeanKeys kéo được bản mới của Gõ Nhanh mà không mất phần đã sửa.

## Build và phát triển

Cần **Xcode** và **Rust** (`rustup` với hai target `aarch64-apple-darwin` và `x86_64-apple-darwin`).

```sh
git submodule update --init vendor/vikey
leankeys/build.sh --version 1.19 --dmg
```

`build.sh` ký app theo thứ tự: Developer ID (khi có `LEANKEYS_SIGN_IDENTITY` và `LEANKEYS_NOTARY_PROFILE`), rồi chứng chỉ tự cấp `LeanKeys Self-Signed` trong Keychain (tạo một lần bằng `sync/make-signing-cert.sh`, giúp giữ quyền Trợ năng qua các lần build), cuối cùng là ký ad-hoc.

Bật bước kiểm tra trước khi push, một lần cho mỗi bản clone:

```sh
git config core.hooksPath .githooks
```

Kiểm tra bằng tay:

```sh
cd core && cargo fmt --check && cargo clippy -- -D warnings && cargo test && cd ..
swift test
sync/check-divergence.sh v1.0.165
```

Công cụ đo gõ hai thứ tiếng: [tools/mixbench/README.md](../tools/mixbench/README.md). Danh sách thử tay trước khi phát hành: [sync/manual-checklist.md](../sync/manual-checklist.md).

## Ghi công và giấy phép

LeanKeys dựa trên các dự án mã nguồn mở sau:

- **[Gõ Nhanh](https://github.com/khaphanspace/gonhanh.org)**: khaphanspace và cộng đồng Gõ Nhanh (`BSD-3-Clause`)
- **[Vikey](https://github.com/tonyminibot/Vikey)**: Tony Dinh (`GPL-3.0`)
- **[OpenKey](https://github.com/tuyenvm/OpenKey)**: Mai Vũ Tuyên (`GPL-3.0`)
- **[UniKey](https://www.unikey.org)** của Phạm Kim Long, qua [ibus-unikey](https://github.com/vn-input/ibus-unikey): bảng chuyển mã cũ (`GPL-2.0+`)

Chi tiết ở [ACKNOWLEDGEMENTS.md](../ACKNOWLEDGEMENTS.md). LeanKeys là dự án độc lập, không liên kết với các dự án trên.

LeanKeys phát hành theo giấy phép [GPL-3.0](../LICENSE). Phần lấy từ Gõ Nhanh giữ giấy phép `BSD-3-Clause` gốc ([LICENSES/gonhanh-BSD-3.txt](../LICENSES/gonhanh-BSD-3.txt)).
