# WatchBridge iOS — Cầu nối thay thế Apple Watch cho iOS 15.8 ↔ watchOS 26.5

**WatchBridge iOS** là bộ giải pháp thay thế ứng dụng Apple Watch gốc, giúp iPhone chạy **iOS 15.8** (như iPhone 6s / 7 / SE1 có **TrollStore** hoặc **Jailbreak Dopamine / palera1n**) kết nối hai chiều độc lập với **Apple Watch chạy watchOS 26.5** mà không bị Apple chặn bởi giới hạn phiên bản `NanoRegistry` / `WatchConnectivity`.

## Kiến trúc 3 thành phần
1. **`WatchBridgeApp/` (iPhone — iOS 15.8+, SwiftUI)**:
   - Giao diện Dark OLED chuẩn Apple Watch app gốc gồm 4 tab: **Đồng hồ của tôi**, **Bộ sưu tập mặt**, **Sức khỏe & Pin**, **Cầu nối**.
   - **Dual Transport + Đồng bộ Thời gian thực (1Hz)**: CoreBluetooth **BLE GATT Server** + **Wi-Fi LAN Bonjour (`_watchbridge._tcp`)** tự đồng bộ đồng hồ từng millisecond (`clockOffsetMs`), đo độ trễ `RTT ms` trực tiếp và đồng bộ trạng thái tức thì hai chiều.
   - **Xem Video cục bộ, YouTube & TikTok trên Apple Watch**: Tích hợp **Local HTTP 206 Range & Proxy Relay Server** (cổng `49268`), bộ tách luồng YouTube/Shorts & TikTok không watermark, trình duyệt TikTok tự bắt link video (`WKWebView` sniffer), tìm kiếm YouTube bằng giọng nói từ Watch và phát mượt trên Apple Watch bằng **AVKit `VideoPlayer`** (đồng bộ phát/dừng/tua/lướt video 2 chiều!).
   - **Thông báo & Ưu tiên Zalo (`vn.com.vng.zingalo`)**: Lọc ứng dụng, quản lý mẫu trả lời nhanh tiếng Việt, báo cuộc gọi Zalo & GSM, hỗ trợ cả **URL Scheme** (`watchbridge://notify?app=zalo&title=...&body=...`) cho Shortcuts.
   - **HealthKit Sync**: Tự động ghi Nhịp tim (BPM), Oxy máu (SpO2), Bước chân từ Apple Watch vào Apple Health trên iOS 15.8.
   - **Camera Remote (AVFoundation)**, **MediaRemote Bridge** (Spotify/YouTube/Zing MP3/Apple Music), **Ping tìm Watch** & 5 cài đặt nhanh (DND, Rạp hát, Im lặng, Đèn pin, Khóa nước).
2. **`WatchBridgeWatch/` (Apple Watch — watchOS 26.5 / tương thích watchOS 10+)**:
   - Ứng dụng đồng hành chạy độc lập (`WKRunsIndependentlyOfCompanionApp = YES`), hỗ trợ hiệu ứng **Liquid Glass** (`.glassEffect()`) khi build bằng Xcode 26 cho watchOS 26.5.
   - Render trực tiếp **6 mẫu Mặt đồng hồ**, nhận thông báo **Zalo + Trả lời nhanh 1 chạm / giọng nói**, màn hình **Cuộc gọi đến**, đo cảm biến sức khỏe thật gửi về iPhone, điều khiển nhạc & xem trước **Camera Remote**.
3. **`Tweak/WatchBridgeBulletinTweak/` (Theos Rootless Tweak `.deb` cho Dopamine / palera1n iOS 15.8)**:
   - Hook trực tiếp `BBServer` (SpringBoard BulletinBoard), `TUCallCenter` (GSM + Zalo CallKit) và `MediaRemote`.
   - Tự động bắt 100% thông báo **Zalo, Messenger, SMS, Cuộc gọi** gửi qua local loopback `127.0.0.1:49265` (fallback Darwin Notification) sang `WatchBridgeApp`, đồng thời thực thi **Quick Reply ngược trực tiếp từ Apple Watch vào Zalo/SMS** không cần mở khóa iPhone!

---

## Cách Build ra file `.ipa` và `.deb`

### Cách 1 — Tự động bằng GitHub Actions (Không cần máy Mac)
1. Push thư mục `WatchBridgeIOS/` lên một repository GitHub của bạn.
2. Vào tab **Actions** → chọn workflow **"Build WatchBridge iOS 15.8 IPA & Rootless Tweak"** → bấm **Run workflow**.
3. Tải về 2 gói artifacts sau ~4 phút:
   - `WatchBridgeIOS-IPAs`:
     - **`WatchBridgeIOS-v1.0.0-TrollStore.ipa`** — đã ký `ldid` kèm entitlements mở rộng cho **TrollStore iOS 15.8** (khuyên dùng!).
     - **`WatchBridgeIOS-v1.0.0-Sideload.ipa`** — bản chuẩn cài qua **AltStore / Sideloadly**.
     - **`WatchBridgeWatch-v1.0.0-watchOS.ipa`** — bản Watch Companion.
   - `WatchBridgeBulletinTweak-Rootless-DEB`:
     - **`com.watchbridge.bulletin_1.0.0_iphoneos-arm64.deb`** — cài qua **Sileo / Zebra** trên iOS 15.8 Jailbreak (Dopamine / palera1n).

### Cách 2 — Build trực tiếp trên máy Mac bằng Xcode
```bash
brew install xcodegen
cd WatchBridgeIOS
xcodegen generate
open WatchBridgeIOS.xcodeproj
```
Chọn Apple ID Signing cho 2 target `WatchBridgeApp` (iOS 15.8) và `WatchBridgeWatch` (watchOS), sau đó nhấn **Run** để cài trực tiếp lên iPhone iOS 15.8 và Apple Watch watchOS 26.5.

---

## Ghép đôi iPhone iOS 15.8 ↔ Apple Watch watchOS 26.5 lần đầu
1. Cài **WatchBridge** lên iPhone iOS 15.8 (qua TrollStore) và lên Apple Watch watchOS 26.5 (qua Xcode hoặc công cụ sideload Watch).
2. *(Nếu iPhone đã Jailbreak)* Cài thêm file `.deb` **WatchBridgeBulletin** qua Sileo rồi Respring máy.
3. Mở **WatchBridge** trên iPhone → sang tab **Cầu nối** xem **Mã PIN 6 số** (mặc định `265158`).
4. Mở **WatchBridge** trên Apple Watch → vuốt sang trang **Cài đặt** → nhập đúng mã PIN 6 số → nhấn **Kết nối lại với PIN**.
5. Khi trạng thái chuyển sang **Bluetooth BLE** hoặc **BLE + Wi-Fi LAN**, quay lại tab **Đồng hồ** bấm **"Thử tin Zalo"** để kiểm tra thông báo & trả lời nhanh hai chiều!
