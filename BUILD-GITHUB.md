# Build XAI-Deep bằng GitHub Actions (không cần Theos trên máy)

Chỉ cần upload code lên GitHub, GitHub tự cài Theos + iOS SDK trên máy macOS của họ,
chạy `make package` và trả về file `.deb` cho bạn tải xuống.

Thời gian mỗi lần build: khoảng **6–10 phút** (lần đầu lâu hơn vì phải tải SDK ~1 GB).

---

## 1. Tạo repo và upload code

1. Vào https://github.com/new → đặt tên (vd `xai-deep`) → **Create repository**
   (Public hay Private đều được, xem mục 6 để biết nên chọn cái nào).
2. Bấm **uploading an existing file** → kéo 5 file này vào (đừng kéo file `.zip`):

   ```
   Makefile
   control
   Tweak.xm
   com.xoainfo.tweak.plist
   HUONG_DAN.md        (không bắt buộc)
   ```

   ⚠️ Tất cả phải nằm ở **thư mục gốc** của repo, không nằm trong thư mục con.

3. Thêm workflow (file này bắt buộc, thiếu là GitHub không build gì cả):

   - Trong repo bấm **Add file → Create new file**
   - Ở ô tên file gõ đúng: `.github/workflows/build.yml`
     (gõ từng dấu `/` nó sẽ tự tạo thư mục)
   - Dán toàn bộ nội dung file `build.yml` trong thư mục `.github/workflows/` của gói zip
   - Bấm **Commit changes**

   > Trên Windows thư mục bắt đầu bằng dấu `.` thường bị ẩn, nên kéo–thả dễ bị thiếu.
   > Dùng cách "Create new file" ở trên là chắc ăn nhất.

---

## 2. Chạy build

- Vào tab **Actions** của repo.
- Lần push đầu tiên workflow tự chạy luôn.
- Muốn chạy lại bằng tay: chọn workflow **Build XAI-Deep** ở cột trái → nút **Run workflow** → **Run workflow**.
- Bấm vào lần chạy đang xoay để xem log trực tiếp (từng bước có dấu ✓ khi xong).

---

## 3. Tải file .deb

1. Vào lần chạy đã xong (dấu ✓ xanh).
2. Kéo xuống mục **Artifacts** → bấm **XAI-Deep-deb** → máy tải về file `XAI-Deep-deb.zip`.
3. Giải nén ra được file:

   ```
   com.xoainfo.tweak_1.0.0_iphoneos-arm64.deb
   ```

   Đây là bản **rootless** (cài vào `/var/jb`), dùng cho Dopamine / palera1n rootless.

---

## 4. Cài lên máy

**Cách 1 – Filza (dễ nhất):** gửi file `.deb` qua Telegram/AirDrop vào máy →
mở bằng Filza → bấm vào file `.deb` → **Install**.

**Cách 2 – Sileo/Zebra:** Filza bấm vào `.deb` → **Open with Sileo** → Install.

**Cách 3 – SSH:**

```bash
scp com.xoainfo.tweak_1.0.0_iphoneos-arm64.deb root@<ip-iphone>:/var/mobile/
ssh root@<ip-iphone>
dpkg -i /var/mobile/com.xoainfo.tweak_1.0.0_iphoneos-arm64.deb
```

Nếu báo thiếu `mobilesubstrate` → cài **ElleKit** (hoặc Substitute) trước rồi cài lại.
Dopamine đã có sẵn ElleKit nên thường không gặp lỗi này.

---

## 5. Sau khi cài (bắt buộc, nếu không sẽ không có tác dụng)

File cấu hình **không** được cài tự động, phải chép tay:

```bash
cp com.xoainfo.tweak.plist /var/mobile/Library/Preferences/
chmod 644 /var/mobile/Library/Preferences/com.xoainfo.tweak.plist
```

Rồi **respring** (hoặc reboot userspace bằng Dopamine).

Đổi máy random: sửa `ReseedToken` (`1` → `2`) trong file plist đó → respring.
Xem đã bốc ra máy nào: `/var/mobile/Library/Preferences/com.xoainfo.tweak.state.plist`, khoá `Model`.

---

## 6. Lưu ý về phút Actions

- **Repo Public:** build thoải mái, không tốn phút, ai cũng xem được code.
- **Repo Private:** trừ phút Actions, máy macOS tính **hệ số ×10**
  (2000 phút free/tháng ≈ 200 phút macOS ≈ khoảng 20–25 lần build).

Code này là tweak cá nhân → nếu muốn giữ kín thì để Private, build vừa phải là đủ.

---

## 7. Lỗi thường gặp

| Lỗi trong log | Cách sửa |
|---|---|
| `Unable to find control file` / `No control file` | `control` chưa upload, hoặc bị nằm trong thư mục con. Phải ở gốc repo |
| `substrate.h file not found` | Makefile thiếu `XAI_LIBRARIES := substrate` — bản trong zip này đã có sẵn |
| `arm64e is not supported` / lỗi link `arm64e` | Workflow đã tự build lại với `ARCHS=arm64`; nếu vẫn lỗi thì sửa dòng `ARCHS := arm64 arm64e` thành `ARCHS := arm64` |
| `No SDK found` / `latest` không tìm thấy | Xem log bước **Install iOS SDK**, nó in ra `Dung SDK: iPhoneOSxx.x.sdk`. Nếu trống thì repo `theos/sdks` đổi tên thư mục, sửa regex trong `build.yml` |
| `make: *** No rule to make target` | `Makefile` không ở gốc repo, hoặc thiếu dòng `include $(THEOS_MAKE_PATH)/tweak.mk` |
| Build xong nhưng cài báo `dependency problems` | Cài ElleKit/Substitute trước (xem mục 4) |
| Workflow không xuất hiện trong tab Actions | File chưa đúng đường dẫn `.github/workflows/build.yml`, hoặc tên file bị thành `build.yml.txt` |
| Cài xong mở app vẫn bị văng | Gửi log crash (`/var/mobile/Library/Logs/CrashReporter/`) để chỉnh tiếp |

---

## 8. Muốn build bản roothide

Máy dùng **roothide Bootstrap** (không phải rootless) thì sửa `Makefile`:

```make
THEOS_PACKAGE_SCHEME := roothide
```

và trong `build.yml`, ở bước **Build package (rootless)**, đổi
`THEOS_PACKAGE_SCHEME=rootless` thành `THEOS_PACKAGE_SCHEME=roothide`, rồi commit lại.
File `.deb` sẽ có đuôi `_iphoneos-arm64` nhưng cài vào `/var/containers/Bundle/tweaksupport`.
