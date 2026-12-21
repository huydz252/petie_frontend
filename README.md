## Kết nối EC2 hiện tại

Ứng dụng mặc định kết nối http://13.212.26.2/api/v1 và hiển thị đăng nhập thật. Chạy web bằng 

```powershell
flutter run -d chrome --web-port=5173
```

Backend EC2 dùng PORT=5000 sau Nginx cổng 80; PUBLIC_URL, CORS và WebSocket đã cập nhật. Nếu cần demo offline, thêm --dart-define=DEMO_MODE=true. HTTPS chưa được cấu hình.

# Petie — PawConnect

Ứng dụng Flutter theo yêu cầu trong `../promt.docx`, kèm API Express/TypeScript và PostgreSQL/Prisma.

## Chạy ngay bằng dữ liệu demo

```powershell
cd D:\nam4\Ki_1\PT_UD_DNT\CK02\petie
flutter pub get
flutter run -d chrome --web-port=5173 --dart-define=DEMO_MODE=true
```

Demo (bật bằng DEMO_MODE=true) không cần máy chủ, cấu hình bản đồ hay Firebase. Dữ liệu thêm thú cưng, bài viết, bình luận, thích, hồ sơ y tế và tin nhắn được lưu bằng SharedPreferences. Ảnh mẫu tải từ Unsplash; nếu mất mạng sẽ có ảnh thay thế. Có thể chọn ảnh từ thư viện hoặc nhập URL. Nhấp hai lần ảnh để thả tim có Lottie và phản hồi rung trên thiết bị hỗ trợ.

## Thẻ QR tìm chủ

Mở tab Thú cưng → **Thẻ QR tìm chủ** → bật thẻ. Người nhặt quét mã sẽ thấy tên/ảnh/giống của bé và có thể gửi lời nhắn, vị trí hiện tại cho chủ mà không cần đăng nhập. Chủ xem các lần quét trong cùng trang và nhận thông báo trong Petie. Có thể tắt thẻ hoặc đổi mã để vô hiệu hóa mã QR cũ. Demo lưu lượt quét trên thiết bị; bản thật dùng API và migration `202612210002_rescue_tags`.

Khi build ứng dụng điện thoại, đặt `WEB_URL` thành địa chỉ HTTPS công khai của bản web để mã QR dẫn tới đúng trang tìm chủ:

```powershell
flutter build apk --dart-define=WEB_URL=https://app.example.com/
```

Trên web, liên kết QR tự dùng địa chỉ trang đang mở. Bản web thật cần `API_URL` HTTPS và backend cho phép origin này trong `CORS_ORIGIN`. Vị trí chỉ được gửi khi người nhặt bấm **Thêm vị trí hiện tại**; trình duyệt yêu cầu HTTPS để lấy GPS.

### Đưa web lên Render

Repo frontend có `render.yaml` cho Render Static Site trên nhánh `qhuy`, build bằng `deploy/render-build.sh` và xuất `build/web`. Script tự cài Flutter 3.47.4 từ repo Flutter chính thức; không dùng Docker. Ban đầu `DEMO_MODE=true`, nên bạn có thể deploy web trước khi cập nhật EC2. Demo chỉ lưu dữ liệu trong trình duyệt của từng người: tin báo từ người quét QR **không đến được thiết bị của chủ nuôi**.

Khi backend EC2 đã cập nhật migration, có HTTPS và `CORS_ORIGIN` cho domain Render: đổi `DEMO_MODE` thành `false` trong `render.yaml`, cấu hình biến môi trường Render `API_URL=https://<domain-backend>/api/v1`, rồi redeploy. Script sẽ từ chối `API_URL` HTTP vì trình duyệt không cho trang HTTPS gọi API HTTP. `CARTO_BASEMAP_API_KEY` có thể đặt thêm nếu dùng bản đồ. `autoDeployTrigger` đang tắt để bạn chủ động deploy.

Các tab: Bảng tin, Thú cưng, SOS, Sổ y tế, Tin nhắn. Chạm avatar ở bảng tin để chọn bé được gắn thẻ khi đăng bài. SOS demo là dữ liệu minh họa, không phải báo cáo cứu hộ ngoài đời.

## Chạy với backend thật

```powershell
cd backend
npm ci
# .env cục bộ đã được tạo với hai secret ngẫu nhiên, không commit file này.
# Máy mới: Copy-Item .env.example .env rồi thay hai secret.
docker compose up -d
npx prisma generate
npx prisma migrate deploy
npm run dev
```

Mở terminal khác tại thư mục Flutter:

```powershell
# Android emulator
flutter run --dart-define=DEMO_MODE=false --dart-define=API_URL=http://10.0.2.2:3000/api/v1
# Web, dùng cổng khớp CORS_ORIGIN trong backend/.env
flutter run -d chrome --web-port=5173 --dart-define=DEMO_MODE=false --dart-define=API_URL=http://localhost:3000/api/v1
```

Với web, đổi `PUBLIC_URL=http://localhost:3000` trong backend/.env để URL ảnh upload truy cập được từ trình duyệt. Với máy thật, dùng IP LAN của máy chạy backend cho cả API_URL và PUBLIC_URL. Debug Android cho phép HTTP cục bộ; bản phát hành dùng HTTPS.

Tài khoản thật được đăng ký ngay trên màn hình đăng nhập. Server kiểm tra quyền sở hữu thú cưng, hồ sơ y tế, báo cáo SOS và thành viên phòng chat. Access token sống 15 phút, refresh token 7 ngày; Dio tự làm mới access token.

## CARTO Positron / OpenStreetMap

Tab SOS dùng flutter_map với ảnh nền CARTO Positron, dữ liệu OpenStreetMap. Ghim SOS và cập nhật vị trí giữ nguyên; không cần sửa backend.

Copy config/maps.example.json thành config/maps.local.json, điền CARTO_BASEMAP_API_KEY của bạn. File local được .gitignore bỏ qua. Chạy:

```powershell
flutter run -d chrome --dart-define-from-file=config/maps.local.json
# Android: bỏ -d chrome hoặc chọn device tương ứng.
flutter build web --dart-define-from-file=config/maps.local.json --no-wasm-dry-run
```

Key được đóng gói vào frontend để gọi CARTO trực tiếp; hãy giới hạn key theo website/ứng dụng trong CARTO dashboard. Với CI, tạo file local từ cấu hình riêng trước khi build. Bản đồ luôn ghi nguồn OpenStreetMap và CARTO. Không có cache tile trên ổ đĩa của app; web sử dụng cache HTTP trình duyệt. Điều kiện dịch vụ: https://carto.com/legal/basemap-terms/.

Nút cập nhật vị trí xin quyền thiết bị và dùng tọa độ của bạn để truy vấn SOS trong 5 km. Khi chưa cấp vị trí, tâm mặc định là TP. Hồ Chí Minh. Tọa độ công khai của báo cáo được dịch 200–500 m bằng offset ổn định theo báo cáo để tránh suy ra vị trí gốc bằng cách lấy trung bình nhiều lần. Số điện thoại SOS không được trả ra API công khai; nút liên hệ tạo phòng chat.

## Firebase và nhắc lịch

FCM không cần thiết để chạy demo. Để dùng thật, tạo Firebase project và cấu hình Android/iOS theo ứng dụng của bạn, thêm google-services.json/GoogleService-Info.plist và Google Services Gradle plugin theo hướng dẫn Firebase. Đặt GOOGLE_APPLICATION_CREDENTIALS trong backend/.env trỏ đến service account riêng tư; chạy Flutter thêm `--dart-define=FIREBASE_ENABLED=true`. Không đưa khóa riêng vào Git.

Backend lọc người dùng trong bán kính 5 km bằng Haversine và gửi FCM theo nhóm tối đa 500 token. Khi app online, Socket.io phát `sos_broadcast`, chat dùng `join_room`, `send_message`, `new_message`; server kiểm tra thành viên trước khi cho vào phòng. Local notifications Android/iOS dùng nextDueDate để nhắc hồ sơ y tế. Cần cấp quyền thông báo; không có nhắc nền trên web/Windows trong phiên bản này.

## Kiến trúc

- lib/domain: hợp đồng repository.
- lib/data: repository API/demo và lưu dữ liệu cục bộ.
- lib/core: Dio/JWT refresh và thông báo.
- lib/presentation: Event, State, BLoC và giao diện.
- backend/prisma: schema gốc, migration và index cho lọc tọa độ.
- backend/src/repositories: truy cập dữ liệu, kiểm tra quyền sở hữu.
- backend/src/services: lọc người nhận SOS, làm mờ tọa độ và gửi FCM.
- backend/src/server.ts: các route có Zod validation, JWT, giới hạn request và xử lý lỗi tập trung.

## Kiểm tra

```powershell
flutter analyze
flutter test
flutter build web
cd backend
npm run build
npm test
npx prisma validate
```

Kiểm thử hiện bao gồm điều hướng, lưu demo, tương tác và khoảng cách làm mờ. Docker engine tại thời điểm triển khai chưa hoạt động nên chưa xác minh tích hợp PostgreSQL, giao nhận FCM, bản đồ có khóa và chạy trên điện thoại. Windows desktop cần bật Developer Mode để Flutter tạo symlink cho plugin. Android release cần cấu hình signing riêng trước khi phát hành.

## Giới hạn triển khai

Token hiện lưu trong SharedPreferences để đồng nhất bản web/demo; trước khi phát hành di động cần chuyển token vào Keychain/Keystore và bổ sung thu hồi refresh token. API chat trả 100 tin gần nhất; bảng tin API phân trang, giao diện hiện tải 50 bài đầu. Không có chức năng xóa tài khoản hay kiểm duyệt nội dung trong phạm vi prompt này. Không tự động gọi số điện thoại từ báo cáo công khai.

Backend đang giữ Prisma 6 để đúng cấu trúc datasource được yêu cầu. `npm audit` còn cảnh báo ở các phụ thuộc bắc cầu của Prisma/Firebase Admin; cần rà soát/nâng phiên bản trước khi đưa lên môi trường công khai.

Kotlin incremental compilation đã tắt cho project này vì Flutter Pub cache ở ổ C: và project ở ổ D:, tránh lỗi khác gốc đường dẫn trên Windows.

## Kết quả xác minh ngày 20 tháng 10 năm 2026

flutter analyze không có lỗi/cảnh báo; 3 kiểm thử Flutter và 3 kiểm thử backend đều qua; Prisma schema hợp lệ; build web và APK debug Android thành công. API smoke test xác minh health, bảo vệ JWT, validation và từ chối refresh token sai. Đã xem giao diện web và kiểm tra điều hướng ở khung 390×844. Chưa cài/chạy APK trên thiết bị thực.


### CORS khi chạy Flutter từ IDE

Backend có CORS_ALLOW_LOCALHOST=true cho phép http/https localhost, 127.0.0.1 và ::1 ở các cổng phát triển ngẫu nhiên (ví dụ 49961). Domain khác vẫn phải nằm trong CORS_ORIGIN. Khi đưa FE lên domain chính thức, đặt CORS_ALLOW_LOCALHOST=false và thêm đúng origin của FE vào CORS_ORIGIN.


