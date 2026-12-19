# Thư mục cập nhật OTA từ xa qua GitHub (`ota-update`)

Thư mục này chứa file firmware `OTA format` để các dongle ở xa tải về tự động khi bạn bấm nút **`Update Firmware Online`** trên Home Assistant.

## Link mặc định trên Dongle
- File firmware: `https://raw.githubusercontent.com/bixpii/luxpower-dongle-c3/main/ota-update/firmware.ota.bin`
- File kiểm tra MD5: `https://raw.githubusercontent.com/bixpii/luxpower-dongle-c3/main/ota-update/firmware.ota.bin.md5`

## Cách phát hành bản cập nhật mới
1. Trên ESPHome, bấm **Install → Manual download → OTA format** để tải về file `.ota.bin`, đổi tên thành `firmware.ota.bin` và chép vào thư mục `ota-update/` này.
2. Tạo file checksum MD5 trên macOS bằng lệnh:
   ```bash
   md5 -q ota-update/firmware.ota.bin > ota-update/firmware.ota.bin.md5
   ```
3. Đẩy lên GitHub:
   ```bash
   git add ota-update/firmware.ota.bin ota-update/firmware.ota.bin.md5
   git commit -m "Release new OTA firmware"
   git push origin main
   ```
4. Mở Home Assistant, vào thiết bị dongle cần nâng cấp (trong mục **Cấu hình**), bấm **`Update Firmware Online`**.
   - Nếu muốn test thử bản riêng trên 1 dongle trước, chỉ cần dán link file test (kèm file `.md5` tương ứng) vào ô **`OTA Firmware URL`** của riêng dongle đó rồi bấm **`Update Firmware Online`**.
