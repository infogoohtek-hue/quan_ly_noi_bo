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
3. Khi lập phiếu, tìm hàng theo tên hoặc mã. Mở **Gợi ý đơn giá** để chọn giá theo nhóm khách hoặc giá từ chứng từ đã lưu. Chọn CNY hoặc USD; nếu dùng USD, nhập tỷ giá quy đổi về CNY trước khi điền đơn giá.
4. Trong **Tài chính**, tạo các quỹ tiền mặt và tài khoản ngân hàng, sau đó ghi phiếu thu chi. Chọn đúng loại giao dịch để cập nhật công nợ hoặc báo cáo vận hành. Mở một tài khoản quỹ để đối soát theo ngày.
5. Mở **Tổng quan → Báo cáo lợi nhuận** để chọn kỳ. Mở **Công việc** để tạo ghi chú và đặt lời nhắc trên iPhone.
6. Để xử lý hàng trả, mở phiếu nhập/xuất gốc. Chứng từ đã chốt cho phép hủy có lý do và lưu lịch sử thao tác. Nếu hệ thống báo hàng, đối tác hoặc quỹ đã ngừng sử dụng, bật bộ lọc hiện các mục đã ngừng rồi mở lại mục liên quan.

Ứng dụng dùng **CNY (Nhân dân tệ)** làm tiền hạch toán. Chứng từ, bảng giá và quỹ mới mặc định CNY, có sẵn lựa chọn **CNY / USD**. CNY có tỷ giá cố định 1 và không cần nhập tỷ giá. Với USD, nhập **1 USD bằng bao nhiêu CNY** theo giao dịch thực tế. Công nợ, giá vốn FIFO và báo cáo tính theo CNY, làm tròn tiền đến 2 số lẻ. Số dư quỹ và phiếu thu chi hiển thị tiền gốc của quỹ; khoản USD được quy đổi CNY để cập nhật công nợ và báo cáo.

### Chuyển dữ liệu VND cũ

Sổ cũ được nhận dạng bằng metadata và vẫn hiển thị VND, không tự đổi nhãn tiền. Chọn **Chuyển CNY** ở đầu màn hình hoặc **Cài đặt → Tiền tệ → Chuyển dữ liệu sang CNY**. Nhập **1 CNY = bao nhiêu VND**, chọn **Kiểm tra và xem trước**, đối chiếu số dư quỹ và công nợ rồi xác nhận. Bản VND gốc được giữ mã hóa trên máy, có thể mở lại ở chế độ chỉ đọc trong Cài đặt và xuất sao lưu có mật khẩu. Nên xuất sao lưu trước khi chuyển. Không ghi dữ liệu mới vào bản VND gốc.

Chuyển đổi giữ nguyên số hiệu, ID, ngày, số lượng và trạng thái chứng từ. Giá VND đổi sang CNY theo tỷ giá nhập (giữ tối đa 10 số lẻ cho đơn giá); giá CNY/USD gốc giữ nguyên, tỷ giá USD đổi về CNY. Giá vốn được phân bổ lại theo cùng lô FIFO, bảo toàn phần còn lại khi giao nhận/trả từng phần. Công nợ và báo cáo được tính lại theo các chứng từ đã chuyển. Vì giá CNY gốc được giữ và các khoản được làm tròn 2 số lẻ, kết quả có thể khác phép chia tổng báo cáo VND cho một tỷ giá duy nhất. Bảng giá CNY gốc được ưu tiên nếu trùng nhóm/quy cách với giá VND chuyển đổi. Phiếu thu chi quá nhỏ thành 0 CNY hoặc tiền tệ ngoài VND/CNY/USD sẽ chặn chuyển đổi để đối chiếu, không lưu một phần.

### Xuất giá đơn hàng

Mở **Kho → Đơn hàng → chọn đơn → Xuất PDF giá đơn hàng**. Chọn **Tiếng Việt** hoặc **中文 (Tiếng Trung)**, xem trước rồi **Lưu PDF** vào Tệp/iCloud Drive. PDF A4 có bảng kẻ cột, tự chia trang và giữ số lượng trên một dòng. Tên hàng tiếng Trung lấy từ **Tên ngoại ngữ** đã lưu cùng dòng đơn; thiếu thì dùng tên gốc. Tên đối tác, ghi chú và đơn vị tùy chỉnh giữ nội dung đã nhập. Tệp có hậu tố **-vi / -zh**. Bản Trung chỉ ghi tiền gốc (CNY là **元**). Bản Việt chỉ ghi tỷ giá và tổng quy đổi CNY khi đơn dùng USD. Không còn quy đổi VND trên PDF của sổ CNY.

### Chạy thử một giao dịch

1. Tạo hàng SP01, đơn vị Cái, một nhà cung cấp và một khách hàng.
2. Nhập kho 10 cái, đơn giá 100 CNY. Tồn 10, phải trả 1.000 CNY.
3. Xuất 3 cái, đơn giá 160 CNY. Doanh thu 480 CNY, giá vốn 300 CNY, lãi gộp 180 CNY, tồn 7.
4. Tạo quỹ CNY và thu khách 480 CNY: công nợ về 0, quỹ tăng 480 CNY.
5. Thử quỹ USD riêng: thanh toán khoản nợ 70 CNY bằng 10 USD với tỷ giá 7. Quỹ giảm 10 USD, công nợ giảm 70 CNY. Thử hủy phiếu để xác nhận cả hai được hoàn lại.

Trước phát hành, chạy **swift test** và build bằng Xcode; workflow IPA cũng chạy kiểm thử trước build. Trên Simulator kiểm tra quỹ CNY/USD, số lẻ, đơn USD, đổi loại tiền, PDF Việt/Trung, đơn 200 dòng và số lượng 1500. Thử nâng cấp từ sổ cũ, chuyển VND → CNY, đóng/mở app, xem sổ gốc, sao lưu/khôi phục trước và sau chuyển. Không xóa bản cài đang chứa dữ liệu thật để thử nghiệm.

## Quy ước của bản đầu

### Quy cách và nhập/xuất theo đơn

- Với **1 kiện = 50 tút**, đặt **đơn vị nhỏ nhất = Tút**, thêm quy cách **Kiện chứa 50 Tút**, chọn **đơn vị mua/bán mặc định = Kiện**. App tự chọn Kiện khi thêm hàng vào đơn; giá và số lượng theo Kiện, còn tồn kho tính chính xác theo Tút và hiển thị ví dụ **2 Kiện 25 Tút**. Các mặt hàng cũ chưa chọn mặc định vẫn dùng đơn vị cơ sở trước đây.
- Nếu đã nhập ngược **đơn vị cơ sở Kiện / quy cách Tút (50)** và hàng chưa có chứng từ: mở **Danh mục → hàng → Sửa → Đổi chiều quy cách đang nhập**, kiểm tra lại giá rồi lưu. Hàng đã có chứng từ không được tự đảo chiều vì sẽ làm sai số lượng lịch sử; cần tạo mã hàng đúng quy cách để sử dụng tiếp.
- Mở **Kho → + → Phiếu nhập kho** hoặc **Tổng quan → Nhập kho**, chọn đơn mua đang chờ nhập. App lấy sẵn đối tác, tiền tệ, tỷ giá, hàng, quy cách và đơn giá. Tick những dòng nhập đợt này, sửa số lượng, kiểm tra tổng rồi chốt. **Chọn tất cả** điền toàn bộ phần còn lại; bỏ tick chỉ bỏ khỏi đợt nhập, giữ dòng trên đơn. Có thể mở trực tiếp đơn và chọn **Lập phiếu nhập kho** để vào cùng màn hình.
- Nhập nhiều đợt được theo dõi bằng các phiếu liên kết với đơn; tổng số lượng không vượt phần còn lại của từng dòng. Hủy phiếu sẽ trả lại số chờ nhập tương ứng. Bản sao dữ liệu cũng được kiểm tra liên kết, đơn giá và số lượng cộng dồn. Xuất kho từ đơn bán dùng cùng quy trình.
- **Nhập kho ngoài đơn / Xuất kho ngoài đơn** dành cho nghiệp vụ độc lập, không giảm phần chờ trên đơn. Nếu hàng thuộc đơn đã có, luôn chọn đơn nguồn thay vì lập phiếu ngoài đơn.

- App dành cho một người dùng trên một iPhone. Tên người thao tác được lưu trong nhật ký cục bộ. Phân quyền nhân viên và đồng bộ nhiều máy cần một kiến trúc chia sẻ dữ liệu nếu công ty muốn mở rộng.
- Giá vốn dùng FIFO theo trình tự chốt phiếu, dựa trên giá nhập và tỷ giá của phiếu. Tiền hạch toán làm tròn đến 2 số lẻ CNY. Kết quả vận hành phục vụ theo dõi nội bộ. Thuế, phân bổ vận chuyển hoặc thuế nhập khẩu vào giá vốn và chênh lệch tỷ giá khi thanh toán cần được xác nhận với khách hàng.
- Mở **Tổng quan → Cài đặt → Sao lưu và khôi phục** để xuất tệp **.soxnk** mã hóa bằng mật khẩu. Khôi phục trên bản cài mới trước khi nhập hồ sơ. Ghi nhớ mật khẩu riêng và chọn vị trí lưu được công ty cho phép. Phiên bản này dùng sao lưu thủ công.
- Trước khi nhập dữ liệu thật, thử đóng mở ứng dụng, xuất và khôi phục bản sao trên bản cài trống, kiểm tra thông báo trên iPhone và đối chiếu số liệu một kỳ mẫu với sổ hiện có.
