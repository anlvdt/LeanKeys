# Thử tay trước khi đăng bản

Cài bản trong DMG: kéo `LeanKeys.app` vào Applications, cấp quyền Trợ năng nếu được hỏi. Để mặc định: Kiểm tra chính tả bật, Gõ [ ] thành Ơ Ư tắt.

Mục có hai ô thì thử hai lần: một lần với **Telex** (lõi Vikey), một lần với **VNI** (lõi Gõ Nhanh). Đổi kiểu gõ ở Cài đặt → Gõ → Kiểu gõ, hoặc trong menu. Mục chỉ có ô Telex (cột VNI ghi —) thì thử một lần với Telex.

Câu thử:
- Telex: `Tieengs Vieejt truowfng hojc`.
- VNI: `Tie61ng Vie65t tru7o72ng ho5c`.

Cả hai phải ra "Tiếng Việt trường học". Không mục nào gõ vào app chứa dữ liệu cá nhân (ghi chú thật, email, chat thật): dùng một tài liệu hoặc kênh thử riêng.

| # | Ở đâu | Thử gì | Telex | VNI |
|---|-------|--------|:-----:|:---:|
| 1 | Chrome | Gõ câu thử vào thanh địa chỉ (gợi ý tự hoàn thành không nuốt dấu), rồi vào một ô nhập trên trang web. | [ ] | [ ] |
| 2 | Spotlight | ⌘Space, gõ câu thử. Chữ không bị lặp hay mất dấu. | [ ] | [ ] |
| 3 | VS Code | Gõ câu thử trong một file và trong ô tìm kiếm (⌘F). | [ ] | [ ] |
| 4 | Slack | Gõ câu thử trong ô soạn tin nhắn của một kênh thử (chưa gửi). | [ ] | [ ] |
| 5 | Terminal | Đang bật tiếng Việt, gõ câu thử sau dấu nhắc lệnh: chữ giữ nguyên như đã gõ, không bỏ dấu, không gõ tắt. Làm lại ở iTerm2 hoặc Warp nếu có. | [ ] | [ ] |
| 6 | Gõ nhanh | Gõ thật nhanh (từ 8 phím/giây) câu `Nguwowfi Vieejt Nam vieets tieesng Vieejt` (VNI: `Ngu7o72i Vie65t Nam vie61t tie61ng Vie65t`) → "Người Việt Nam viết tiếng Việt" ở thanh địa chỉ Chrome, một ô nhập trên trang web, VS Code, TextEdit, Slack (chưa gửi). Không mất chữ, không đảo chữ, không sót dấu. | [ ] | [ ] |
| 7 | Nếu mục 6 lỗi | Ghi lại app bị lỗi. Tăng thời gian chờ sau mỗi lần sửa chữ (micro giây, 0–30000; mặc định fast 1000, slow 8000): `defaults write io.github.anlvdt.leankeys LeanKeys.settleMicros.fast -int 5000` (Chrome, Slack…) hoặc `defaults write io.github.anlvdt.leankeys LeanKeys.settleMicros.slow -int 20000` (Terminal, VS Code). Thoát và mở lại LeanKeys, thử lại mục 6. Đạt khi mục 6 không lỗi, hoặc đạt sau khi tăng (ghi giá trị vào ghi chú bản phát hành). Bỏ chỉnh: `defaults delete io.github.anlvdt.leankeys LeanKeys.settleMicros.fast` (và `.slow`). | [ ] | [ ] |
| 8 | Caps Lock | Bật Caps Lock, gõ câu thử: ra "TIẾNG VIỆT TRƯỜNG HỌC". Tắt Caps Lock, gõ tiếp bình thường. | [ ] | [ ] |
| 9 | Chữ hoa với Shift | Trong TextEdit, gõ `DDaif Loan` (VNI: `D9ai2 Loan`), giữ Shift khi gõ `DD` (`D`) và `L`: ra "Đài Loan", không ra "đài Loan". | [ ] | [ ] |
| 10 | Kiểm tra chính tả · bật | TextEdit: gõ `class ` và `more `: giữ nguyên "class", "more". Gõ câu thử: vẫn ra đúng tiếng Việt. | [ ] | — |
| 11 | Kiểm tra chính tả · tắt | Cài đặt → Gõ: tắt "Kiểm tra chính tả". Gõ `class `: ra chữ Telex thuần, không trả lại "class". Câu thử vẫn đúng. Bật lại sau khi thử. | [ ] | — |
| 12 | Return sau từ được trả lại | Gõ `more` rồi Return ngay: tin nhắn được gửi trong kênh Slack thử, một form trên trang web được gửi. Chữ trước đó không đổi. | [ ] | — |
| 13 | Dấu câu sau từ được trả lại | Gõ `more` hoặc `class` rồi `,`; làm lại với `.`. Dấu phẩy, dấu chấm hiện đúng một lần. | [ ] | — |
| 14 | Gõ W thành Ư · Gõ [ ] thành Ơ Ư | Cài đặt → Gõ. Tắt "Gõ W thành Ư": `w` đứng một mình ra "w". Bật "Gõ [ ] thành Ơ Ư": `[` ra "ơ", `]` ra "ư". Trả về mặc định sau khi thử. | [ ] | — |
| 15 | Đặt dấu | Cài đặt → Gõ → Đặt dấu. "Mới": `hoaf` (VNI `hoa2`) ra "hoà". "Cũ": ra "hòa". | [ ] | [ ] |
| 16 | Phím chuyển Việt/Anh | Bấm ⌃Space: icon đổi V ⇄ E, gõ đúng theo chế độ. Cài đặt → Gõ → bấm vào phím tắt, đặt phím khác: phím mới chạy, phím cũ không còn tác dụng. Trả về ⌃Space. | [ ] | — |
| 17 | Nhớ Việt/Anh theo ứng dụng | Bật (Cài đặt → Gõ → Hệ thống). Tắt tiếng Việt ở TextEdit, bật ở Slack; chuyển qua lại vài lần, mỗi app giữ đúng trạng thái của nó. | [ ] | — |
| 18 | Gõ tắt | Cài đặt → Gõ tắt: thêm `vn` → `Việt Nam`. Gõ `vn` + Space ở TextEdit, Chrome, Slack (chưa gửi): ra "Việt Nam" đúng một lần. Xuất… ra tệp, xoá dòng đó, Nhập… lại: dòng trở lại. Xoá dòng sau khi thử. | [ ] | [ ] |
| V1 | ⌃⌫ đổi từ vừa gõ · TextEdit | Gõ `cos ` ra "có ", bấm ⌃⌫ → "cos "; bấm ⌃⌫ lần nữa → "có ". Gõ `beer ` ra "bể ", bấm ⌃⌫ → "beer ". | [ ] | — |
| V2 | ⌃⌫ · Chrome | Một ô nhập trên trang web: như V1, không mất hay lặp chữ. Thanh địa chỉ: gõ `cos ` rồi ⌃⌫ → "cos "; chữ gợi ý không bị mất. | [ ] | — |
| V3 | ⌃⌫ · Slack | Ô soạn tin (chưa gửi): như V1. ⌃⌫ khi chưa có từ nào để đổi thì xoá một từ như thường. | [ ] | — |
| V4 | ⌃⌫ · Terminal, VS Code | Terminal: ⌃⌫ đi thẳng tới app, không đổi từ. VS Code: gõ `cos `, bấm ⌃⌫ (xoá một từ như thường), rồi gõ `toi thich`: ra đúng "tôi thích", không chữ nào bị ăn hay mọc thêm. | [ ] | — |
| V5 | ⌃⌫ · VNI | Gõ dở một từ (`vie65`) rồi ⌃⌫: trả lại phím gốc. Khi không có gì để trả lại (vừa gõ xong từ, đầu dòng), ⌃⌫ xoá một từ như thường. | — | [ ] |
| V6 | ⌃⌫ · tắt Kiểm tra chính tả | Tắt "Kiểm tra chính tả", thử lại V1: ⌃⌫ vẫn đổi từ. Bật lại sau khi thử. | [ ] | — |
| V7 | ⌃⌫ · gõ tiếp sau khi đổi | Gõ `cos `, ⌃⌫ ra "cos ", rồi gõ `toi thich `: ra "tôi thích " bằng tiếng Việt. Giữ ⌃⌫ sau `cos `: từ chỉ đổi một lần, không nhấp nháy. | [ ] | — |
| U1 | Ứng dụng · tuỳ chỉnh | Cài đặt → Ứng dụng → Thêm ứng dụng: thêm TextEdit, đặt "Tiếng Việt: Tắt". Chuyển sang TextEdit: icon hiện E, gõ `vieejt ` ra nguyên chữ. Chuyển app khác: về lại như trước. Bỏ tuỳ chỉnh (nút ✕) sau khi thử. | [ ] | — |
| U2 | Ứng dụng · Terminal | Bật "Gõ tiếng Việt trong Terminal": gõ câu thử trong Terminal ra tiếng Việt. Tắt lại: chữ giữ nguyên như mục 5. | [ ] | — |
| U3 | Ứng dụng · điều khiển máy khác | Điều khiển một máy Windows qua MacViewer, TeamViewer hoặc UltraViewer. Để công tắc của app đó tắt, bật bộ gõ bên Windows: gõ `tieengs vieejt` ra "tiếng việt" một lần, không lỗi, không bỏ dấu hai lần. Bật công tắc, tắt bộ gõ bên Windows: LeanKeys gõ được tiếng Việt sang máy kia. | [ ] | — |
| M1 | Menu bar · icon | Tiếng Việt: phím đặc có chữ V. English: khung mảnh, chữ E mờ. Đổi chế độ: icon đổi ngay. Bật "Giảm chuyển động" của macOS: icon vẫn đổi đúng. | [ ] | — |
| M2 | Menu bar · bấm | Bấm trái hoặc bấm phải vào icon: mở menu (Tiếng Việt/English, Telex/VNI, Công cụ chữ, Cài đặt…, Thoát). Option + bấm, hoặc bấm chuột giữa: đổi Việt/Anh ngay, không mở menu. | [ ] | — |
| M3 | Menu bar · Tắt trong app | Ở TextEdit, menu → "Tắt trong TextEdit": có dấu chọn, gõ ra nguyên chữ. Bỏ chọn: gõ lại tiếng Việt. | [ ] | — |
| M4 | Công cụ chữ | Chép một đoạn tiếng Việt, menu → Công cụ chữ → một lệnh chuyển (ví dụ bỏ dấu): đoạn chép được đổi đúng; lệnh hoàn tác trả lại như cũ. "Mở bảng chuyển mã…" mở được cửa sổ chuyển văn bản và tệp. | [ ] | — |
| M5 | Chế độ tối | Menu, cửa sổ Cài đặt (cả 4 tab) đều đọc rõ; công tắc màu xanh bảng, liên kết ở Giới thiệu màu tím. | [ ] | — |
| M6 | Secure Input | Vào một ô mật khẩu (Terminal: `sudo -v`): icon hiện ổ khoá trên nền đặc; đầu menu có dòng "⚠︎ … đang chặn gõ tiếng Việt". Ra khỏi ô mật khẩu: icon về lại V hoặc E. | [ ] | — |
| C1 | Cập nhật · bản mới nhất | Máy có mạng, đang chạy bản mới nhất: Cài đặt → Giới thiệu → "Kiểm tra cập nhật": hiện "Bạn đang dùng bản mới nhất". | [ ] | — |
| C2 | Cập nhật · tự động | Máy đang chạy bản self-signed cũ hơn bản trên GitHub: để LeanKeys chạy, không gõ phím một lúc (nó kiểm tra lúc mở và mỗi giờ). App tự thoát, tự mở lại ở bản mới (Giới thiệu hiện đúng số bản), gõ được ngay, không phải cấp lại quyền Trợ năng. | [ ] | — |
| C3 | Cập nhật · bấm tay | Bản cũ hơn: bấm "Kiểm tra cập nhật" ở Giới thiệu một lần. Thấy "Đang tải bản mới… N%" (cũng hiện trong menu), rồi "Đang cài — LeanKeys sẽ tự mở lại"; app mở lại ở bản mới. | [ ] | — |
| C4 | Cập nhật · không có mạng | Tắt Wi-Fi, bấm "Kiểm tra cập nhật": "Không kiểm tra được, thử lại sau" và nút "Thử lại"; không có chữ tiếng Anh. Bật Wi-Fi, bấm "Thử lại": chạy như C1 hoặc C3. | [ ] | — |
| C5 | Cập nhật · bản ad-hoc bị từ chối | Bản mới ký ad-hoc (`leankeys/build.sh` trên máy không có chứng chỉ, đặt DMG làm bản tải về): báo "Không cài được bản mới", app vẫn chạy bản cũ, gõ được. | [ ] | — |
| A1 | Cài mới | Trên tài khoản macOS chưa từng cài: mở app, chỉ một màn hình với nút "Cấp quyền Trợ năng". Bấm, LeanKeys hiện trong danh sách Trợ năng; bật một công tắc là app tự mở lại và gõ được. | [ ] | — |
| A2 | Cửa sổ chào bị che hoặc đã đóng | Đưa cửa sổ chào ra sau một cửa sổ khác, hoặc đóng hẳn, rồi cấp quyền Trợ năng: LeanKeys tự mở lại đúng một lần và gõ được. | [ ] | — |
| A3 | Mở cùng máy | "Mở LeanKeys khi đăng nhập" bật: khởi động lại máy, LeanKeys tự chạy, gõ được ngay. | [ ] | — |
| A4 | Lên từ bản cũ | Máy đang chạy bản trước (đã từng bật tính năng đã bỏ: tự sửa, từ giữ nguyên, gợi ý gõ tắt…): cài bản mới. Gõ được ngay; Cài đặt chỉ còn 4 tab Gõ · Gõ tắt · Ứng dụng · Giới thiệu; bảng gõ tắt cũ vẫn còn. | [ ] | — |
| K1 | Phím đi thẳng · ô đăng nhập | Safari, rồi Chrome, một trang đăng nhập: gõ `nguyenvana` vào ô Email hoặc Username khi đang bật tiếng Việt: chữ giữ nguyên, không thành "nguyễnvana". | [ ] | — |
| K2 | Phím đi thẳng · ô khó nhận | Bật tiếng Việt, gõ `nguyenvana` vào: ô Username của một form AppKit có nhãn rời (Cài đặt hệ thống → Người dùng & Nhóm → thêm tài khoản), ô "Số điện thoại" của một trang đăng nhập ngân hàng hoặc ví điện tử, ô đăng nhập của Slack hoặc Discord (đăng xuất trước). Chữ giữ nguyên ở cả ba. | [ ] | — |
| K3 | Phím đi thẳng · trình quản lý mật khẩu | Bitwarden, 1Password hoặc Passwords của Apple, sửa một mục: gõ `nguyenvana` vào ô tên người dùng và `JBSWY3DPEHPK3PXP` vào ô khoá TOTP: giữ nguyên từng chữ. Ô "Tên người dùng" của hộp thoại xin mật khẩu quản trị cũng giữ nguyên. | [ ] | — |
| P1 | Riêng tư · máy sạch | Trên tài khoản chưa từng dùng LeanKeys: Cài đặt → Giới thiệu → "Nhật ký gỡ lỗi" tắt. Gõ vài câu rồi xem `~/Library/Application Support/LeanKeys`: không có tệp học từ (`learn*.bin`) nào. | [ ] | — |
| P2 | Nhật ký gỡ lỗi không lộ chữ gõ | Giới thiệu → bật "Nhật ký gỡ lỗi", gõ `xin chào bạn` rồi Enter, mở `~/Library/Logs/LeanKeys/debug.log`: không có chữ nào đã gõ, phím chữ hiện là `char`. Không có tệp `/tmp/gonhanh_debug.log` mới. Tắt "Nhật ký gỡ lỗi": tệp bị xoá. | [ ] | — |

Quy tắc phát hành (spec 2026-11-28-privacy-opt-in §5): bản phát hành không học và không ghi nhật ký gì từ chữ người dùng gõ khi họ chưa đồng ý. `sync/release.sh` tự chạy `swift test --filter PrivacyDefaultsTests` và từ chối DMG có `debug.keep`; máy phát triển bật hết chỉ bằng cài đặt của máy đó.

Chỉ gõ `yes` khi cả 62 ô đều đạt.
