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

## Cách dùng nhanh

* Chạy mô phỏng/kiểm tra phần cứng bằng các file `.vhd` trên trình mô phỏng VHDL (như ModelSim).
* Chạy giao diện trực quan bằng lệnh `python elevator_hud.py` (đặt chung thư mục với các file RTL nếu chạy chế độ mô phỏng RTL trực tiếp).
