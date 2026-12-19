# Yan LuxDongle Flasher (macOS & Android)

Công cụ chuyên dụng để **Backup Firmware Gốc (4 MB)**, **Nạp Firmware ESPHome** và **Khôi phục về Firmware Gốc** cho Dongle LuxPower (ESP32-C3) qua cáp USB-TTL (cổng HDMI).

---

## 1. Tải & Cài đặt

### Trên máy tính Mac (macOS)
- Tải file **`LuxPower-Dongle-Flasher-macOS.zip`** ngay trong thư mục `tools/` này.
- Giải nén và kéo **`LuxPower Dongle Flasher.app`** vào thư mục **Applications (Ứng dụng)** rồi mở lên dùng (không cần gõ lệnh Terminal).

### Trên điện thoại Android (Samsung S22 Ultra / Android 8.0+)
- Tải trực tiếp file **`Yan-LuxDongle-Flasher.apk`** ngay trong thư mục `tools/` này (hoặc trong tab **Actions** trên GitHub).
- Cài file **`Yan-LuxDongle-Flasher.apk`** lên điện thoại.
- Chuẩn bị thêm **đầu chuyển USB-C OTG** để cắm bộ chuyển **USB-TTL (CH340 / CP2102)** vào điện thoại.

---

## 2. Cách đưa Dongle vào Boot Mode (bắt buộc trước khi Backup / Nạp)

1. **Rút cáp USB-TTL** khỏi máy tính / điện thoại (ngắt nguồn Dongle hoàn toàn).
2. Dùng dây nối **chân HDMI 12** với **GND (chân HDMI 16 hoặc 17)**.
3. **Cắm lại USB-TTL** vào máy tính / điện thoại, **đợi đúng 2 giây** rồi **rút dây nối HDMI 12 khỏi GND**.
4. Quan sát đèn LED trên Dongle **không sáng** là đã vào Boot Mode thành công.
   - Khi bật **`Tự nhận Boot Mode`**, phần mềm sẽ tự động nhận chip và hiện badge xanh **`● ESP32-C3 • <MAC>`** sau ~2 giây.

---

## 3. Giải thích các nút chức năng

| Nút bấm | Chức năng | Khi nào dùng? |
|---|---|---|
| **Backup Gốc (4 MB)** | Đọc toàn bộ **4 MB** Flash gốc (gồm cả firmware hãng, SN, Wi-Fi gốc). Tự đọc mã **SN (`DGxxxxxxxx`)**, chỉ cần nhập **PIN** (có thể bỏ trống) và tự gắn 6 ký tự **MAC** ở cuối: `SN-PIN-stock-backup-MAC6.bin`. | **Luôn làm đầu tiên** trước khi nạp ESPHome cho một Dongle mới để giữ lại bản zin theo đúng từng con. |
| **Nạp Firmware Mới** | Nạp firmware ESPHome ở địa chỉ `0x0`. Có 2 nguồn:<br>• **GitHub (tự tải mới nhất):** Tự tải `firmware/yan-lux-dongle-firmware.factory.bin` về nạp, không cần chọn file.<br>• **File trên máy:** Tự chọn file `*.factory.bin` trên máy. | Dùng để cài mới ESPHome cho Dongle gốc hoặc nạp lại bản `.factory.bin`. |
| **Backup + Nạp Tự Động** *(trên Mac)* | Chạy nối tiếp 1 lần: Đọc MAC → Backup 4 MB gốc → Nạp ngay firmware ESPHome mới. | Khi cần làm nhanh trọn gói 1 con Dongle mới. |
| **Khôi phục Gốc** | Tự đọc **MAC** của Dongle đang cắm, tự tìm trong **Thư mục Backup** đúng file có đuôi `-<MAC6>.bin` và nạp lại ở `0x0`. | Khi muốn đưa Dongle từ ESPHome **trở về firmware gốc của hãng** mà không sợ nạp nhầm SN của con khác. |

---

## 4. Chọn Tốc độ (Baud Rate) phù hợp

- **`115200` (Mặc định – Khuyên dùng khi Backup):** Chạy ổn định nhất qua dây nối HDMI rời, tránh nhiễu.
- **`230400`:** Nhanh gấp đôi `115200`, khá ổn định nếu dây tiếp xúc chắc.
- **`460800`:** Nạp firmware rất nhanh (~18 giây), nhưng khi **Backup 4 MB** dễ bị nhiễu đường truyền trên một số bộ chuyển HDMI.

---

## 5. Xử lý nhanh các lỗi thường gặp

- **`No serial data received` / `Failed to connect`:**
  - Chưa vào được Boot Mode → làm lại bước 2 (nhớ nối **HDMI 12 → GND** *trước* khi cắm nguồn).
  - Kiểm tra lại 2 dây **TX ↔ RX** (phải cắm chéo TX của USB-TTL vào RX của Dongle và ngược lại) và dây nguồn **5V / GND**.
- **`Invalid head of packet (0x29)` ngay khi mới kết nối:**
  - Dongle đang chạy ESPHome bình thường (chưa vào Boot Mode) nên đang gửi log ra cổng serial. Hãy rút nguồn và vào lại Boot Mode.
- **`Invalid head of packet (0x4B / 0x09): Possible serial noise or corruption` (xảy ra giữa lúc Backup):**
  - Do tốc độ `460800` bị nhiễu dây HDMI khi đọc 4 MB liên tục.
  - **Cách sửa:** Hạ **Tốc độ** xuống **`115200`** (hoặc `230400`), **rút USB-TTL đưa lại vào Boot Mode**, rồi bấm chạy lại.
- **`Could not open port` / `Resource busy`:**
  - Đóng các tab trình duyệt hoặc phần mềm khác đang mở cổng USB-TTL (ESPHome Web, Arduino, Serial Monitor...) rồi bấm **Làm mới**.

---

## 6. Cấu trúc thư mục `tools/`

- `LuxPower-Dongle-Flasher-macOS.zip`: Bản app macOS đóng gói sẵn (giải nén là chạy).
- `Yan-LuxDongle-Flasher.apk`: File cài đặt app Android (cài thẳng lên điện thoại Samsung / Android).
- `LuxPowerDongleFlasher.swift`: Mã nguồn giao diện macOS (Swift / AppKit).
- `build_mac_app.sh`: Script tự biên dịch & đóng gói `.app` trên macOS.
- `app-icon-master.png`: Logo ứng dụng độ phân giải `1024×1024`.
- `android-flasher/`: Mã nguồn app Android OTG (`Yan LuxDongle Flasher`, tự build thành `.apk` qua GitHub Actions).
