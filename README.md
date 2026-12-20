# Điều khiển thang máy 4 tầng (VHDL) & Giao diện mô phỏng HUD

Project làm mô phỏng bộ điều khiển thang máy 4 tầng (tầng `0` đến `3`), chia mạch thành các khối VHDL rõ ràng kèm giao diện Python HUD để quan sát trạng thái và bấm gọi tầng trực quan.

## Các file chính trong repo

* **`elevator_top.vhd`**: Khối nối tổng (`top-level`), ghép các module con lại thành hệ thống hoàn chỉnh.
* **`controller.vhd`**: Máy trạng thái (FSM) điều phối lên/xuống/dừng/mở cửa theo yêu cầu chờ và chiều di chuyển hiện tại.
* **`request_reg.vhd`**: Lưu các lệnh gọi tầng (`hall_up`, `hall_down`, `cab_req`), lọc nút không hợp lệ ở tầng biên và xóa lệnh khi cửa mở đúng tầng.
* **`door_timer.vhd`**: Bộ đếm chu kỳ clock dùng cho thời gian mở cửa và thời gian di chuyển giữa các tầng.
* **`display.vhd`**: Giải mã số tầng hiện tại sang đèn báo tầng (`floor_led`) và mã LED 7 đoạn (`floor_seg`).
* **`tb_elevator.vhd`**: Testbench kiểm thử tự động các kịch bản của mạch.
* **`elevator_hud.py`**: Giao diện trực quan bằng Python để theo dõi từng chu kỳ clock, tín hiệu, đèn LED/7 đoạn và bấm gọi tầng tương tác.

## HƯỚNG DẪN CÀI ĐẶT VÀ CHẠY ỨNG DỤNG MÔ PHỎNG THANG MÁY VHDL BẰNG GHDL
Bước 1: Tải toàn bộ source code của dự án
- Mở GitHub chứa dự án.
- Nhấn Code → Download ZIP để tải toàn bộ source code.
- Giải nén file ZIP vào một thư mục trên máy tính.
- Đảm bảo các file sau nằm trong cùng một thư mục:
**`elevator_top.vhd`**, **`controller.vhd`**, **`request_reg.vhd`**, **`door_timer.vhd`**, **`display.vhd`**, **`tb_elevator.vhd`**, **`elevator_hud.py`**.


Bước 2: Cài đặt Python 3
- Tải và cài đặt Python 3.
- Trong quá trình cài đặt, chọn Add Python to PATH.
- Đảm bảo Python có hỗ trợ Tkinter để chạy giao diện đồ họa.
Kiểm tra Python đã được cài đặt thành công bằng lệnh:
python --version


Bước 3: Cài đặt trình mô phỏng VHDL GHDL
- Tải và cài đặt GHDL.
- Sau khi cài đặt, thêm đường dẫn chứa file thực thi GHDL vào biến môi trường PATH.
- GHDL sẽ được sử dụng để biên dịch và mô phỏng các file VHDL trong dự án.
Kiểm tra GHDL đã được cài đặt thành công bằng lệnh:
ghdl --version


Bước 4: Mở dự án bằng Visual Studio Code
- Mở Visual Studio Code (VS Code).
- Chọn File → Open Folder.
- Chọn thư mục dự án đã giải nén ở Bước 1.
- Kiểm tra lại các file Python và VHDL đã xuất hiện trong Explorer.
- Mở Terminal tích hợp trong VS Code bằng tổ hợp phím:
Ctrl + `


Bước 5: Chạy ứng dụng mô phỏng
Trong Terminal của VS Code, kiểm tra Python và GHDL bằng hai lệnh:
python --version
ghdl --version


Nếu cả hai đều hoạt động bình thường, chạy ứng dụng bằng lệnh:
python elevator_hud.py


Sau khi chạy thành công, giao diện mô phỏng thang máy (Elevator HUD) sẽ xuất hiện.

Giao diện sẽ sử dụng GHDL để mô phỏng phần cứng VHDL thực tế (Real VHDL RTL Simulation) và hiển thị trạng thái hoạt động của thang máy trực quan trên màn hình.
