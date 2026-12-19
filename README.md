# LuxPower Dongle ESP32-C3 (`yan-lux-dongle`)

Firmware ESPHome hoàn chỉnh chạy trên mạch **ESP32-C3** (`ESP-IDF`, `ESPHome 2026.11.1+`) dùng thay thế hoặc nâng cấp Wi-Fi Dongle cho Inverter **LuxPower / EG4** (hỗ trợ cả **1 pha** và **3 pha**). Chỉ cần **1 file `.bin` duy nhất** cho mọi thiết bị, cấu hình Wi-Fi và tên từng máy trực tiếp qua giao diện web tiếng Việt.

---

## Cấu trúc thư mục

- [`luxpower-dongle-c3-factory.yaml`](luxpower-dongle-c3-factory.yaml): File cấu hình ESPHome chính (được chia rõ 2 khu vực độc lập: **Dongle Core** ở nửa trên và **Bộ tính tiền điện EVN** trong khối `packages: evn_tou_billing:` ở nửa dưới).
- [`components/captive_portal/`](components/captive_portal/): Component Captive Portal tiếng Việt (`192.168.4.1`) hỗ trợ quét Wi-Fi, đặt tên thiết bị lưu vào NVS (tự đổi mDNS & MQTT prefix), và nạp OTA `.bin` qua trình duyệt.
- [`ota-update/`](ota-update/README.md): Thư mục chứa `firmware.ota.bin` + `.md5` để cập nhật OTA từ xa qua nút **`Update Firmware Online`** trên Home Assistant.
- [`luxpower-stock.bin`](luxpower-stock.bin): File dump firmware gốc (4 MB) dùng để tham khảo/khôi phục khi cần.

---

## Sơ đồ chân phần cứng (ESP32-C3)

| Chân GPIO | Chức năng | Ghi chú |
| :--- | :--- | :--- |
| **`GPIO0`** | Điều khiển chiều RS485 (`rs485_dir`) | `inverted: true` |
| **`GPIO2`** | UART RX (`uart_modbus`) | 19200 bps |
| **`GPIO3`** | UART TX (`uart_modbus`) | 19200 bps |
| **`GPIO4`** | Nút nhấn cơ Reset cứng | `INPUT_PULLUP`, nhấn nhả in log; **giữ 10 giây** để reset Wi-Fi & tên |
| **`GPIO5`** | Đèn LED **Wi-Fi** | Active-LOW — **sáng đứng** khi đã vào Wi-Fi, **nhấp nháy 1Hz** khi mất kết nối / AP mode |
| **`GPIO6`** | Đèn LED **INV** (Inverter) | Active-LOW — **sáng đứng** khi đọc được Inverter, **nhấp nháy 1Hz** khi mất kết nối |
| **`GPIO7`** | Đèn LED **Cloud** (LuxCloud) | Active-LOW — **sáng đứng** khi kết nối LuxCloud, **nhấp nháy 1Hz** khi ngắt kết nối |

> **Hiệu ứng khi Reset thành công:** Khi giữ nút **`GPIO4`** liên tục đủ **10 giây**, cả **3 đèn LED (`GPIO5`, `GPIO6`, `GPIO7`) sẽ bật sáng đứng đồng thời 1 giây** để báo hiệu (lúc này bạn có thể nhả tay ngay), sau đó thiết bị xoá Wi-Fi & tên tuỳ chỉnh trong NVS và tự khởi động lại về chế độ **AP Mode**.

---

## Tính năng nổi bật

### 1. Giao tiếp Inverter thông minh (RS485 / UART)
- **Tự động dò giao thức mỗi 8 giây** khi chưa thấy Inverter: tự chuyển đổi giữa **Dongle 18-byte** (cổng Wi-Fi Dongle) và **Modbus RTU 8-byte** (cổng RS485).
- **Tự nhận diện Model & Số pha:** Tự đọc firmware & thanh ghi Inverter để nhận diện model (`GEN2-LB-EU 14K`, `LXP-LB`, `SNA`, `TriP2 3P`, ...) và tự phân biệt **1 Pha / 3 Pha**.

### 2. Đồng bộ LuxCloud (`TCP:4346`) & LuxLocal (`TCP:8000`)
- **LuxCloud:** Duy trì kết nối trực tiếp lên server LuxPower (`TCP:4346`), tự đẩy dữ liệu mỗi 180 giây và nhận lệnh cài đặt từ app/web LuxPower. Hỗ trợ chọn vùng server (`Châu Á`, `Đông Nam Á`, `Châu Âu`, `Châu Phi`, `Bắc Mỹ`, `VN`), công tắc khoá IP server (`LuxCloud Fixed Server`) và công tắc bật/tắt đẩy Cloud (`LuxCloud Upload`).
- **LuxLocal:** Mở server TCP nội bộ cổng `8000` (tối đa 4 client đồng thời) cho các tích hợp nội bộ / app đọc trực tiếp qua LAN.

### 3. Captive Portal tiếng Việt & Đặt tên từng máy (`192.168.4.1`)
- Khi chưa có Wi-Fi (hoặc sau 60 giây mất Wi-Fi), dongle tự phát Wi-Fi **`dg-<MAC>`** (mật khẩu: **`0393656939`**).
- Truy cập **`http://192.168.4.1`** để:
  - Quét và chọn mạng Wi-Fi (hỗ trợ băng tần 2.4GHz).
  - Đặt **tên thiết bị** (`dev_name`, tự áp dụng cho mDNS `<tên>.local` & MQTT topic) và **tên hiển thị** tiếng Việt.
  - **Nạp firmware OTA (`.ota.bin`)** trực tiếp ngay trên trang web cấu hình.

### 4. MQTT TLS & Home Assistant Auto Discovery
- Kết nối MQTT qua TLS (`port 8883`), tự động tạo thiết bị trên Home Assistant gồm:
  - **56 cảm biến Inverter:** PV1/PV2/PV3 (Áp, Dòng, Công suất, Sản lượng), Pin (SOC, Áp, Dòng, Sạc/Xả, Nhiệt độ), Lưới 1P/3P, Phụ tải, Tần số, WAN IP, Serial, Firmware...
  - **14 điều khiển:** Công suất/dòng sạc & xả, điện áp sạc/cắt, SOC cắt/EOD, công tắc sạc AC 60 phút, bật/tắt Inverter, khởi động lại Dongle/Inverter, xoá dữ liệu.
  - **Giám sát mất điện & mất pha (`1P` / `3P`):** Tự nhận biết `Có điện`, `Mất điện`, hoặc `Mất pha R/S/T` (chống nhiễu 30 giây).

### 5. Bộ tính tiền điện EVN tự động `1 Pha (5 bậc)` / `3 Pha (3 giá)` & Tiết kiệm Mặt trời
- Tách thành **thiết bị phụ riêng** trên Home Assistant (`<tên> Tính tiền`) và **tự động lọc entity theo số pha** (26 entities khi chạy **1 Pha**, hoặc 52 entities khi chạy **3 Pha**), chia rõ 3 mục:
  - **Cảm biến:** Nhóm **`Tổng hợp - ...`** (12 mục hôm nay / hôm qua / tháng này) + nhóm riêng cho pha đang dùng (**10 mục `1P - ...`** cho 5 bậc kWh & VND, hoặc **36 mục `3P - ...`** cho 3 khung giờ). Các entity của pha không dùng sẽ tự động được ẩn/xoá khỏi Home Assistant.
  - **Chẩn đoán:** `Chế độ tính tiền` (`1 Pha (5 bậc)` / `3 Pha (3 giá)`), `Khung giờ điện`, `Đơn giá hiện tại`.
  - **Cấu hình:** Nút `Đặt lại bộ đếm tiền điện EVN`.
- **Biểu giá áp dụng (đã gồm 8% VAT):**
  - **Chế độ `3 Pha (3 giá)`:** **Thấp điểm** `1.376 đ`, **Bình thường** `2.123 đ`, **Cao điểm** `3.873 đ`.
  - **Chế độ `1 Pha (5 bậc)` (sinh hoạt EVN từ 01/11/2026):** `Bậc 1` (`0–100`): `2.053,08 đ`, `Bậc 2` (`101–200`): `2.472,12 đ`, `Bậc 3` (`201–400`): `3.125,52 đ`, `Bậc 4` (`401–700`): `3.732,48 đ`, `Bậc 5` (`701+`): `4.151,52 đ`; tiền tiết kiệm Mặt trời tính theo chênh lệch thực tế trên hoá đơn (`Tiền(Lưới + PV) - Tiền(Lưới)`).
- Lấy giờ chuẩn **SNTP** (`Asia/Ho_Chi_Minh`) và tự dự phòng bằng **RTC của Inverter** khi mất Internet; tự lưu vào NVS mỗi 15 phút và khi tắt/khởi động lại để không mất số liệu.

---

## Hướng dẫn biên dịch & nạp trên ESPHome

1. Đảm bảo trong `secrets.yaml` của ESPHome có đủ 3 mục:
   ```yaml
   ota_password: "..."
   mqtt_username: "..."
   mqtt_password: "..."
   ```
2. Chép nội dung file `luxpower-dongle-c3-factory.yaml` vào ESPHome Dashboard và bấm **Save → Validate** (component `captive_portal` sẽ tự động tải từ GitHub, không cần chép thư mục `components/` thủ công).
3. Trong **ESPHome Dashboard**:
   - **Nạp cho thiết bị test qua mạng:** đảm bảo `use_address:` dưới mục `wifi:` trỏ đúng mDNS/IP thiết bị (ví dụ `nha_cua_yan.local`), rồi bấm **Install → On the network**.
   - **Xuất file nạp hàng loạt:** chọn **Install → Manual download** để tải `firmware.factory.bin` (nạp qua cáp USB lần đầu) hoặc `firmware.ota.bin` (nạp qua Captive Portal / `ota-update/`).
4. **Reset Wi-Fi về mặc định:** Nhấn giữ nút cơ **`GPIO4`** liên tục **10 giây** cho tới khi cả 3 đèn LED bật sáng đứng 1 giây rồi tự khởi động lại vào `192.168.4.1`.

---

## Hướng dẫn Flash mới cho Dongle gốc (lần đầu qua USB-TTL)

Tham khảo phần cứng: [galets/eg4-dongle](https://github.com/galets/eg4-dongle)

1. **Chuẩn bị file firmware (`Factory format`):**
   - Trong ESPHome Dashboard, chọn **Install → Manual download → `Factory format`** để tải về file **`firmware.factory.bin`** (chứa đầy đủ bootloader + partition table + firmware, **không** dùng file `.ota.bin` để nạp trắng lần đầu).
2. **Đưa Dongle gốc vào chế độ Bootloader (đã test thực tế):**
   - **GND** của USB-TTL nối vào chân **HDMI 16 hoặc 17** trên cổng dongle (cả hai đều hoạt động).
   - Nối chân **HDMI 12** với **GND** để đưa mạch vào chế độ Boot.
   - Cắm USB-TTL vào máy tính để cấp nguồn khởi động, **đợi 2 giây rồi mới ngắt chân HDMI 12 khỏi GND** (đèn LED trên dongle không sáng là đã vào Boot mode thành công).

   ![Đấu nối USB-TTL với Dongle qua mạch ra chân HDMI](images/dongle-wiring.jpg)
3. **Kiểm tra cổng USB, nhận chip & Backup firmware gốc (khuyến nghị):**
   - Tìm tên cổng USB-TTL đang cắm trên macOS (hoặc dùng `COMx` nếu trên Windows):
     ```bash
     ls /dev/cu.usb*
     ```
   - Đọc thử Chip ID (thay `/dev/cu.usbserial-0001` bằng cổng vừa tìm được):
     ```bash
     python3 -m esptool --port /dev/cu.usbserial-0001 --baud 115200 chip_id
     ```

   ![Kết quả kiểm tra chip ESP32-C3 bằng esptool](images/esptool-chip-id.png)
   - Backup lại toàn bộ firmware gốc 4 MB (`luxpower-stock.bin`) với tốc độ cao **`460800` bps** (~90 giây; có thể tăng lên `921600` nếu cáp USB-TTL ổn định):
     ```bash
     python3 -m esptool --chip esp32c3 --port /dev/cu.usbserial-0001 --baud 460800 read_flash 0 0x400000 luxpower-stock.bin
     ```
4. **Nạp firmware mới (`firmware.factory.bin`) ở offset `0x0`:**
   ```bash
   python3 -m esptool --chip esp32c3 --port /dev/cu.usbserial-0001 --baud 460800 write_flash -z 0x0 firmware.factory.bin
   ```
   *(Nạp xong rút USB-TTL ra khỏi máy tính; có thể dùng nút cơ `GPIO4` trên dongle để reset cứng khi giữ 10 giây.)*
5. **Cấu hình lần đầu qua Captive Portal:**
   - Cấp nguồn cho dongle (hoặc cắm vào Inverter), chờ ~10 giây (hoặc **60 giây** nếu bo từng lưu Wi-Fi cũ không tìm thấy) rồi dùng điện thoại kết nối Wi-Fi **`dg-<MAC>`** (mật khẩu: **`0393656939`**).
   - Mở **`http://192.168.4.1`**, nhập **Tên thiết bị** cho nhà khách (vd: `Nhà Chính`) → chọn **Wi-Fi nhà khách** + mật khẩu → bấm **Lưu & Khởi động lại**.
6. **Hoàn tất trên Home Assistant:**
   - Thiết bị tự xuất hiện trên Home Assistant qua MQTT cùng thiết bị phụ **`<Tên> Tính tiền`**.
   - Vào mục **Cấu hình** của thiết bị chính, nhập đúng mã 10 ký tự **`Dongle SN`** (in trên tem dongle gốc) và chọn đúng **`LuxCloud Server`** để đồng bộ lên LuxCloud.

> **Cập nhật từ xa sau này:** Xem hướng dẫn tại [`ota-update/README.md`](ota-update/README.md) để đẩy `.ota.bin` lên GitHub và bấm nút **`Update Firmware Online`** trên Home Assistant.
