# Sổ Xuất Nhập

Ứng dụng quản lý xuất nhập khẩu nội bộ cho iPhone chạy iOS 17 trở lên. Giao diện tiếng Việt viết bằng SwiftUI. Dữ liệu nghiệp vụ được mã hóa và lưu trong SwiftData trên máy. Khóa được lưu trong Keychain của thiết bị. App có thể sử dụng ngoại tuyến.

## Mở và chạy

1. Chép toàn bộ thư mục dự án sang máy Mac có Xcode 16 trở lên. Dùng bản Xcode đáp ứng yêu cầu hiện hành của Apple nếu cần phát hành.
2. Mở **SoXuatNhap.xcodeproj**. Chọn scheme **SoXuatNhap**, chọn iPhone Simulator và nhấn **Run**.
3. Để chạy máy thật, chọn Team trong **Signing & Capabilities**, điền Bundle Identifier thuộc tài khoản của bạn và chọn chiếc iPhone để chạy. Giữ Bundle Identifier ổn định qua các bản cập nhật để tiếp tục truy cập dữ liệu trên máy.

Chạy kiểm thử nghiệp vụ từ thư mục chứa **Package.swift** bằng lệnh **swift test**. Các ca kiểm thử này tập trung vào phần tính toán và dữ liệu.

Để kiểm tra biên dịch cho iPhone Simulator trên Mac mà không cần ký ứng dụng, chạy lệnh sau.

    xcodebuild -project SoXuatNhap.xcodeproj -scheme SoXuatNhap \
      -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

## Cài bản thử qua USB từ Windows

1. Mở khóa iPhone và cắm cáp USB hỗ trợ truyền dữ liệu. Nếu iPhone hỏi **Tin cậy máy tính này?**, chọn **Tin cậy** rồi nhập mã khóa trên điện thoại. Ứng dụng cần **iOS 17 trở lên**.
2. Đưa thư mục mã nguồn lên một repo **Private** trên GitHub, gồm cả thư mục **.github**, **App**, **Sources**, **Tests**, **SoXuatNhap.xcodeproj** và tệp **Package.swift**. Nếu dùng GitHub Desktop, chọn **File → Add Local Repository**, tạo repo tại thư mục dự án nếu được nhắc, commit rồi chọn **Publish repository → Keep this code private**.
3. Mở repo trên GitHub, chọn **Actions → Build IPA for USB → Run workflow**. Workflow chạy trên macOS và tạo bản dành cho iPhone thật. Khi lượt chạy thành công, mở mục **Artifacts**, tải **SoXuatNhap-USB** và giải nén để lấy **SoXuatNhap.ipa**.
4. Trên Windows, cài **AltServer** cùng iTunes và iCloud theo [hướng dẫn chính thức của AltStore](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows). Mở iTunes để kiểm tra iPhone xuất hiện và bật **Wi-Fi Sync** theo hướng dẫn của AltStore.
5. Giữ cáp USB. Ở khay hệ thống Windows, giữ **Shift** và bấm biểu tượng **AltServer**. Chọn **Sideload .ipa…**, chọn iPhone, rồi chọn **SoXuatNhap.ipa** và đăng nhập Apple Account trong AltServer để ký và cài bản thử. [Tài liệu AltServer](https://faq.altstore.io/release-notes/altserver)
6. Khi iPhone yêu cầu, vào **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị** để tin cậy tài khoản ký app. Bật **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển**, khởi động lại và xác nhận. Sau đó mở **Sổ Xuất Nhập**. [Hướng dẫn Chế độ nhà phát triển](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)

Workflow tạo IPA chưa ký. AltServer ký bằng Apple Account của bạn khi cài. Với tài khoản miễn phí, bản ký thử có thời hạn 7 ngày. Khi sửa mã nguồn, đẩy bản mới lên GitHub, chạy workflow lại rồi cài IPA mới. [Thông tin tài khoản thử nghiệm](https://developer.apple.com/help/account/basics/about-your-developer-account)

## Quy trình sử dụng

1. Trong **Danh mục**, tạo hàng hóa, đơn vị cơ sở, quy cách đóng gói, khách hàng và nhà cung cấp. Thiết lập bảng giá theo nhóm khách và quy cách nếu sử dụng giá sỉ/lẻ hoặc giá đại lý.
2. Trong **Kho**, tạo đơn đặt mua hoặc bán khi cần theo dõi giao nhận. Từ chi tiết đơn, lập phiếu nhập/xuất từng đợt. Có thể lập phiếu kho trực tiếp nếu phát sinh ngoài đơn. Đơn hàng ghi nhận phần chờ nhập hoặc chờ giao, còn phiếu kho ghi nhận biến động tồn và công nợ.
3. Khi lập phiếu, tìm hàng theo tên hoặc mã. Mở **Gợi ý đơn giá** để chọn giá theo nhóm khách hoặc giá từ chứng từ đã lưu. Chọn tiền tệ và tỷ giá VND trước khi điền đơn giá.
4. Trong **Tài chính**, tạo các quỹ tiền mặt và tài khoản ngân hàng, sau đó ghi phiếu thu chi. Chọn đúng loại giao dịch để cập nhật công nợ hoặc báo cáo vận hành. Mở một tài khoản quỹ để đối soát theo ngày.
5. Mở **Tổng quan → Báo cáo lợi nhuận** để chọn kỳ. Mở **Công việc** để tạo ghi chú và đặt lời nhắc trên iPhone.
6. Để xử lý hàng trả, mở phiếu nhập/xuất gốc. Chứng từ đã chốt cho phép hủy có lý do và lưu lịch sử thao tác. Nếu hệ thống báo hàng, đối tác hoặc quỹ đã ngừng sử dụng, bật bộ lọc hiện các mục đã ngừng rồi mở lại mục liên quan.

Chứng từ và dòng bảng giá mới mặc định dùng **CNY (Nhân dân tệ)**. Nhập tỷ giá thực tế (1 CNY bằng bao nhiêu VND) trước khi lưu; app không tự gán tỷ giá. Chứng từ cũ giữ nguyên tiền tệ, công nợ và báo cáo vẫn quy đổi về VND.

Để xuất giá đơn hàng, mở **Kho → Đơn hàng → chọn đơn → Xuất PDF giá đơn hàng**. Xem trước, phóng to để kiểm tra rồi chọn **Lưu PDF** để lưu vào Tệp/iCloud Drive. PDF A4 có thông tin đối tác, trạng thái, bảng hàng, đơn giá và tổng tiền theo tiền tệ của đơn, kèm tổng quy đổi VND. Đơn dài tự chia trang và lặp tiêu đề bảng. PDF thể hiện toàn bộ giá trị đơn, kể cả khi đã giao/nhận một phần; đơn bị hủy có chú thích riêng.

Trên màn hình xem trước, chọn **Tiếng Việt** hoặc **中文 (Tiếng Trung)**. Tiêu đề, nhãn cột, trạng thái, ngày tháng, định dạng số và các đơn vị thông dụng đổi theo ngôn ngữ đã chọn. Tên hàng tiếng Trung lấy từ **Tên ngoại ngữ** đã lưu cùng dòng đơn hàng; nếu chưa có thì dùng tên gốc. Tên đối tác, ghi chú và đơn vị tùy chỉnh giữ nội dung đã nhập. Tệp lưu có hậu tố **-vi** hoặc **-zh**. Cột SL được mở rộng; số lượng và các ô số tự co cỡ chữ để giữ đầy đủ giá trị trên một dòng.

Kiểm tra trên iPhone Simulator trước khi phát hành: tạo đơn mua/bán mới để xác nhận CNY và tỷ giá trống; mở sửa đơn VND/USD cũ để xác nhận tiền tệ, tỷ giá giữ nguyên. Xuất PDF đơn một dòng, đơn 200 dòng, tên hàng song ngữ Việt/Trung dài và ghi chú nhiều trang; kiểm tra dấu tiếng Việt, chữ Trung, ngắt trang, tiêu đề bảng, tổng tiền, rồi lưu và mở lại tệp trong Tệp. Thử cả giao nhận một phần, đơn hủy và hủy hộp thoại lưu.

Bản PDF tiếng Trung chỉ hiển thị giá và tổng theo tiền tệ gốc của đơn; CNY được ghi **元**. Không hiển thị tỷ giá hoặc tổng quy đổi VND trên bản tiếng Trung. Bản tiếng Việt vẫn có thông tin quy đổi như trước.

## Chạy thử một giao dịch

1. Tạo hàng **SP01 – Hàng mẫu**, đơn vị **Cái**, một nhà cung cấp và một khách hàng.
2. Mở **Kho → dấu + → Phiếu nhập kho**. Nhập số lượng **10**, đổi tiền tệ từ **CNY** sang **VND**, rồi nhập đơn giá **100000**. Tồn kho là **10 cái** và phải trả nhà cung cấp **1.000.000 VND**.
3. Lập **Phiếu xuất kho** cho khách. Chọn **VND** trước khi nhập số lượng **3** và đơn giá **160000**. Báo cáo ghi doanh thu **480.000 VND**, giá vốn **300.000 VND**, lãi gộp **180.000 VND** và tồn **7 cái**.
4. Tạo quỹ tiền mặt, sau đó lập phiếu **Khách thanh toán** với số tiền **480000**. Công nợ khách về **0 VND**, quỹ tăng **480.000 VND** và lãi gộp vẫn là **180.000 VND**.

## Quy ước của bản đầu

- App dành cho một người dùng trên một iPhone. Tên người thao tác được lưu trong nhật ký cục bộ. Phân quyền nhân viên và đồng bộ nhiều máy cần một kiến trúc chia sẻ dữ liệu nếu công ty muốn mở rộng.
- Giá vốn dùng FIFO theo trình tự chốt phiếu, dựa trên giá nhập và tỷ giá của phiếu. Tiền quy đổi làm tròn đến VND. Kết quả vận hành phục vụ theo dõi nội bộ. Thuế, phân bổ vận chuyển hoặc thuế nhập khẩu vào giá vốn và chênh lệch tỷ giá khi thanh toán cần được xác nhận với khách hàng.
- Mở **Tổng quan → Cài đặt → Sao lưu và khôi phục** để xuất tệp **.soxnk** mã hóa bằng mật khẩu. Khôi phục trên bản cài mới trước khi nhập hồ sơ. Ghi nhớ mật khẩu riêng và chọn vị trí lưu được công ty cho phép. Phiên bản này dùng sao lưu thủ công.
- Trước khi nhập dữ liệu thật, thử đóng mở ứng dụng, xuất và khôi phục bản sao trên bản cài trống, kiểm tra thông báo trên iPhone và đối chiếu số liệu một kỳ mẫu với sổ hiện có.
