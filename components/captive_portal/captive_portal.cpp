#include "captive_portal.h"
#include "esphome/core/application.h"
#include "esphome/core/defines.h"
#include "esphome/core/hal.h"
#include "esphome/core/helpers.h"
#include "esphome/core/log.h"
#include "esphome/core/preferences.h"
#include "esphome/components/wifi/wifi_component.h"
#ifdef USE_MQTT
#include "esphome/components/mqtt/mqtt_client.h"
#endif

#include <algorithm>
#include <cctype>
#include <cstring>
#include <vector>
#include <nvs.h>
#include <nvs_flash.h>
#include <esp_ota_ops.h>
#include <esp_mac.h>
#include <lwip/sockets.h>
#include <arpa/inet.h>

namespace esphome {
namespace captive_portal {

static const char *const TAG = "custom_portal";
static const char *const NVS_NS = "cust_portal";
static const char *const NVS_KEY_NAME = "dev_name";
static const char *const NVS_KEY_DISP = "dev_disp";

CaptivePortal *global_captive_portal = nullptr;

// Stored in Flash (.rodata), zero heap RAM cost when idle.
static const char INDEX_HTML[] = R"HTML(<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Yan-IoT DEV • LuxPower Dongle</title>
<style>
  *{box-sizing:border-box;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
  body{margin:0;padding:16px;background:#f3f5f8;color:#1f2937}
  .card{max-width:420px;margin:14px auto;background:#fff;border-radius:14px;padding:20px;box-shadow:0 6px 20px rgba(0,0,0,.08)}
  .brand{display:inline-block;font-size:11px;font-weight:700;letter-spacing:.6px;text-transform:uppercase;color:#1d4ed8;background:#dbeafe;padding:3px 9px;border-radius:999px;margin-bottom:8px}
  h2{margin:0 0 4px;font-size:20px;color:#0f172a}
  .sub{font-size:13px;color:#64748b;margin-bottom:14px}
  label{display:block;font-size:13px;font-weight:600;margin:12px 0 5px;color:#334155}
  input,select{width:100%;padding:10px 12px;border:1px solid #cbd5e1;border-radius:8px;font-size:15px;background:#fff}
  input:focus,select:focus{outline:none;border-color:#2563eb;box-shadow:0 0 0 3px rgba(37,99,235,.15)}
  .hint{font-size:12px;color:#64748b;margin-top:4px}
  .btn{width:100%;margin-top:16px;padding:12px;border:0;border-radius:10px;background:#2563eb;color:#fff;font-size:15px;font-weight:600;cursor:pointer}
  .btn-ota{background:#0f172a}
  .btn:disabled{opacity:.6}
  .btn-sm{padding:6px 10px;font-size:12px;border:1px solid #cbd5e1;border-radius:6px;background:#f8fafc;color:#334155;cursor:pointer;font-weight:600}
  .wifi-head{display:flex;align-items:center;justify-content:space-between;margin:12px 0 6px}
  .wifi-head label{margin:0}
  .wifi-list{border:1px solid #cbd5e1;border-radius:8px;max-height:175px;overflow-y:auto;background:#f8fafc}
  .wifi-item{display:flex;align-items:center;justify-content:space-between;padding:9px 12px;border-bottom:1px solid #e2e8f0;cursor:pointer;font-size:14px}
  .wifi-item:last-child{border-bottom:0}
  .wifi-item:hover,.wifi-item.active{background:#eff6ff}
  .wifi-meta{font-size:12px;color:#475569;white-space:nowrap;margin-left:8px}
  .msg{margin-top:12px;padding:10px;border-radius:8px;font-size:13px;display:none}
  .ok{background:#dcfce7;color:#166534}
  .err{background:#fee2e2;color:#991b1b}
  .sep{border:0;border-top:1px solid #e2e8f0;margin:20px 0 14px}
  .ota-title{font-size:14px;font-weight:700;color:#0f172a;margin:0 0 6px}
  .prog{width:100%;height:8px;background:#e2e8f0;border-radius:999px;overflow:hidden;margin-top:10px;display:none}
  .bar{height:100%;width:0;background:#2563eb;transition:width .15s}
  .foot{text-align:center;font-size:11px;color:#94a3b8;margin-top:16px}
</style>
</head>
<body>
<div class="card">
  <span class="brand">Yan-IoT DEV</span>
  <h2>Cấu hình LuxPower Dongle</h2>
  <div class="sub">Đặt tên thiết bị và kết nối Wi-Fi</div>
  <form id="f">
    <label for="name">Tên thiết bị (Device Name)</label>
    <input id="name" name="name" maxlength="40" placeholder="vd: Bác Bộ hoặc Nhà Chính" autocomplete="off">
    <div class="hint" id="preview">Entity sẽ có dạng: <b>sensor.dg_...</b> (nếu để trống)</div>

    <div class="wifi-head">
      <label>Mạng Wi-Fi xung quanh</label>
      <button class="btn-sm" id="scan_btn" type="button">Quét lại</button>
    </div>
    <div class="wifi-list" id="wifi_list"><div class="wifi-item">Đang quét Wi-Fi...</div></div>

    <label for="ssid">Tên Wi-Fi (SSID)</label>
    <input id="ssid" name="ssid" required placeholder="Chọn ở danh sách trên hoặc tự nhập">

    <label for="psk">Mật khẩu Wi-Fi</label>
    <input id="psk" name="psk" type="password" placeholder="Nhập mật khẩu Wi-Fi">

    <button class="btn" id="btn" type="submit">Lưu &amp; Khởi động lại</button>
    <div class="msg" id="msg"></div>
  </form>

  <hr class="sep">
  <div class="ota-title">Nâng cấp Firmware (OTA)</div>
  <div class="hint">Chọn file <b>*.ota.bin</b> để cập nhật trực tiếp qua Wi-Fi</div>
  <input id="fw" type="file" accept=".bin" style="margin-top:8px;padding:8px">
  <button class="btn btn-ota" id="ota_btn" type="button">Nạp Firmware</button>
  <div class="prog" id="prog"><div class="bar" id="bar"></div></div>
  <div class="msg" id="ota_msg"></div>

  <div class="foot">Powered by Yan-IoT DEV • ESP32-C3</div>
</div>
<script>
const slug = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase().replace(/[^a-z0-9_-]/g, '_').replace(/_+/g, '_').replace(/^[_-]+|[_-]+$/g, '').slice(0, 24);
const nameEl = document.getElementById('name');
const prevEl = document.getElementById('preview');
const listEl = document.getElementById('wifi_list');
const scanBtn = document.getElementById('scan_btn');
const ssidEl = document.getElementById('ssid');
const pskEl = document.getElementById('psk');
const msgEl = document.getElementById('msg');

function updatePreview() {
  const disp = nameEl.value.trim();
  const s = slug(disp);
  prevEl.innerHTML = s
    ? 'Thiết bị: <b>' + disp.replace(/</g, '&lt;') + '</b> • Entity: <b>sensor.' + s.replace(/-/g, '_') + '_...</b>'
    : 'Để trống sẽ dùng mặc định <b>dg-&lt;mac&gt;</b>';
}
nameEl.addEventListener('input', updatePreview);

fetch('/info.json').then(r => r.json()).then(d => {
  if (d.disp || d.name) { nameEl.value = d.disp || d.name; updatePreview(); }
}).catch(() => {});

function signalBars(rssi) {
  if (rssi >= -55) return '▂▄▆█';
  if (rssi >= -68) return '▂▄▆░';
  if (rssi >= -80) return '▂▄░░';
  return '▂░░░';
}

async function loadWifis(forceScan = false) {
  scanBtn.disabled = true;
  listEl.innerHTML = '<div class="wifi-item">Đang quét Wi-Fi xung quanh...</div>';
  try {
    const r = await fetch(forceScan ? '/wifis.json?scan=1' : '/wifis.json');
    const list = await r.json();
    if (!list.length) {
      listEl.innerHTML = '<div class="wifi-item">Không tìm thấy mạng Wi-Fi nào. Bấm Quét lại hoặc tự nhập SSID.</div>';
    } else {
      listEl.innerHTML = '';
      list.forEach(w => {
        const div = document.createElement('div');
        div.className = 'wifi-item';
        const left = document.createElement('span');
        left.textContent = w.ssid;
        const right = document.createElement('span');
        right.className = 'wifi-meta';
        right.textContent = (w.lock ? '🔒 ' : '') + signalBars(w.rssi) + ' ' + w.rssi + ' dBm';
        div.appendChild(left);
        div.appendChild(right);
        div.onclick = () => {
          document.querySelectorAll('.wifi-item').forEach(x => x.classList.remove('active'));
          div.classList.add('active');
          ssidEl.value = w.ssid;
          pskEl.focus();
        };
        listEl.appendChild(div);
      });
    }
  } catch (e) {
    listEl.innerHTML = '<div class="wifi-item">Lỗi quét Wi-Fi, hãy tự nhập SSID bên dưới.</div>';
  }
  scanBtn.disabled = false;
}
scanBtn.addEventListener('click', () => loadWifis(true));
loadWifis(false);

document.getElementById('f').addEventListener('submit', async e => {
  e.preventDefault();
  const btn = document.getElementById('btn');
  btn.disabled = true;
  msgEl.style.display = 'none';
  const body = new URLSearchParams({
    name: slug(nameEl.value),
    disp: nameEl.value.trim(),
    ssid: ssidEl.value.trim(),
    psk: document.getElementById('psk').value
  });
  try {
    const r = await fetch('/save', { method: 'POST', body });
    const txt = await r.text();
    msgEl.className = 'msg ' + (r.ok ? 'ok' : 'err');
    msgEl.textContent = txt;
    msgEl.style.display = 'block';
  } catch (err) {
    msgEl.className = 'msg ok';
    msgEl.textContent = 'Đã gửi cấu hình! Thiết bị đang khởi động lại...';
    msgEl.style.display = 'block';
  }
});

document.getElementById('ota_btn').addEventListener('click', () => {
  const file = document.getElementById('fw').files[0];
  const otaMsg = document.getElementById('ota_msg');
  const otaBtn = document.getElementById('ota_btn');
  const prog = document.getElementById('prog');
  const bar = document.getElementById('bar');
  if (!file) {
    otaMsg.className = 'msg err';
    otaMsg.textContent = 'Vui lòng chọn file firmware .ota.bin trước!';
    otaMsg.style.display = 'block';
    return;
  }
  otaBtn.disabled = true;
  otaMsg.style.display = 'none';
  prog.style.display = 'block';
  bar.style.width = '0%';
  const xhr = new XMLHttpRequest();
  xhr.open('POST', '/update', true);
  xhr.upload.onprogress = e => {
    if (e.lengthComputable) bar.style.width = Math.round((e.loaded / e.total) * 100) + '%';
  };
  xhr.onload = () => {
    otaMsg.className = 'msg ' + (xhr.status === 200 ? 'ok' : 'err');
    otaMsg.textContent = xhr.responseText || (xhr.status === 200 ? 'Thành công! Đang khởi động lại...' : 'Lỗi nạp firmware');
    otaMsg.style.display = 'block';
    if (xhr.status !== 200) otaBtn.disabled = false;
  };
  xhr.onerror = () => {
    otaMsg.className = 'msg err';
    otaMsg.textContent = 'Mất kết nối trong khi nạp firmware!';
    otaMsg.style.display = 'block';
    otaBtn.disabled = false;
  };
  xhr.send(file);
});
</script>
</body>
</html>)HTML";

static std::string url_decode(const std::string &in) {
  std::string out;
  out.reserve(in.size());
  for (size_t i = 0; i < in.size(); i++) {
    if (in[i] == '+') {
      out += ' ';
    } else if (in[i] == '%' && i + 2 < in.size()) {
      char hex[3] = {in[i + 1], in[i + 2], 0};
      out += static_cast<char>(strtol(hex, nullptr, 16));
      i += 2;
    } else {
      out += in[i];
    }
  }
  return out;
}

static std::string get_form_param(const std::string &body, const std::string &key) {
  std::string prefix = key + "=";
  size_t pos = 0;
  while (pos < body.size()) {
    size_t amp = body.find('&', pos);
    if (amp == std::string::npos) amp = body.size();
    if (body.compare(pos, prefix.size(), prefix) == 0) {
      return url_decode(body.substr(pos + prefix.size(), amp - pos - prefix.size()));
    }
    pos = amp + 1;
  }
  return "";
}

static std::string json_escape(const std::string &s) {
  std::string out;
  out.reserve(s.size() + 4);
  for (char c : s) {
    if (c == '"' || c == '\\') out += '\\';
    if (static_cast<unsigned char>(c) >= 0x20) out += c;
  }
  return out;
}

std::string CaptivePortal::sanitize_name(const std::string &raw) {
  std::string out;
  out.reserve(24);
  for (char c : raw) {
    unsigned char uc = static_cast<unsigned char>(c);
    if (std::isalnum(uc)) {
      out += static_cast<char>(std::tolower(uc));
    } else if (c == '-' || c == '_' || c == ' ') {
      char sep = (c == ' ') ? '_' : c;
      if (!out.empty() && out.back() != sep) out += sep;
    }
    if (out.size() >= 24) break;
  }
  while (!out.empty() && (out.back() == '-' || out.back() == '_')) out.pop_back();
  return out;
}

std::string CaptivePortal::load_device_name_nvs() {
  nvs_handle_t h;
  if (nvs_open(NVS_NS, NVS_READONLY, &h) != ESP_OK) return "";
  char buf[32] = {0};
  size_t len = sizeof(buf);
  esp_err_t err = nvs_get_str(h, NVS_KEY_NAME, buf, &len);
  nvs_close(h);
  if (err != ESP_OK) return "";
  return sanitize_name(std::string(buf));
}

bool CaptivePortal::save_device_name_nvs(const std::string &name) {
  nvs_handle_t h;
  if (nvs_open(NVS_NS, NVS_READWRITE, &h) != ESP_OK) return false;
  esp_err_t err;
  if (name.empty()) {
    err = nvs_erase_key(h, NVS_KEY_NAME);
    if (err == ESP_ERR_NVS_NOT_FOUND) err = ESP_OK;
  } else {
    err = nvs_set_str(h, NVS_KEY_NAME, name.c_str());
  }
  if (err == ESP_OK) err = nvs_commit(h);
  nvs_close(h);
  return err == ESP_OK;
}

std::string CaptivePortal::load_device_display_nvs() {
  nvs_handle_t h;
  if (nvs_open(NVS_NS, NVS_READONLY, &h) != ESP_OK) return "";
  char buf[48] = {0};
  size_t len = sizeof(buf);
  esp_err_t err = nvs_get_str(h, NVS_KEY_DISP, buf, &len);
  nvs_close(h);
  if (err != ESP_OK) return "";
  return std::string(buf);
}

bool CaptivePortal::save_device_display_nvs(const std::string &disp) {
  nvs_handle_t h;
  if (nvs_open(NVS_NS, NVS_READWRITE, &h) != ESP_OK) return false;
  esp_err_t err;
  if (disp.empty()) {
    err = nvs_erase_key(h, NVS_KEY_DISP);
    if (err == ESP_ERR_NVS_NOT_FOUND) err = ESP_OK;
  } else {
    size_t cut = disp.size();
    if (cut > 44) {
      cut = 44;
      while (cut > 0 && (static_cast<uint8_t>(disp[cut]) & 0xC0) == 0x80) cut--;
    }
    std::string trimmed = disp.substr(0, cut);
    err = nvs_set_str(h, NVS_KEY_DISP, trimmed.c_str());
  }
  if (err == ESP_OK) err = nvs_commit(h);
  nvs_close(h);
  return err == ESP_OK;
}

static esp_err_t handle_root(httpd_req_t *req) {
  httpd_resp_set_type(req, "text/html; charset=utf-8");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  return httpd_resp_send(req, INDEX_HTML, HTTPD_RESP_USE_STRLEN);
}

static esp_err_t handle_redirect(httpd_req_t *req) {
  httpd_resp_set_status(req, "302 Found");
  httpd_resp_set_hdr(req, "Location", "http://192.168.4.1/");
  return httpd_resp_send(req, "", 0);
}

static esp_err_t handle_info(httpd_req_t *req) {
  std::string name = global_captive_portal ? global_captive_portal->get_custom_name() : "";
  std::string disp = global_captive_portal ? global_captive_portal->get_display_name() : "";
  std::string json = "{\"name\":\"" + json_escape(name) + "\",\"disp\":\"" + json_escape(disp) + "\"}";
  httpd_resp_set_type(req, "application/json");
  return httpd_resp_send(req, json.c_str(), json.size());
}

static esp_err_t handle_wifis(httpd_req_t *req) {
  struct WifiEntry {
    std::string ssid;
    int rssi;
    bool lock;
  };
  std::vector<WifiEntry> entries;

  if (wifi::global_wifi_component != nullptr) {
    bool force_scan = (httpd_req_get_url_query_len(req) > 0);
    if (force_scan || wifi::global_wifi_component->get_scan_result().empty()) {
      // Let ESPHome's WiFiComponent run the scan (its event handler drains esp_wifi_scan_get_ap_records).
      wifi::global_wifi_component->start_scanning();
      if (force_scan) {
        vTaskDelay(pdMS_TO_TICKS(2500));
      } else {
        for (int t = 0; t < 18; t++) {
          vTaskDelay(pdMS_TO_TICKS(200));
          if (!wifi::global_wifi_component->get_scan_result().empty()) break;
        }
      }
    }

    for (const auto &res : wifi::global_wifi_component->get_scan_result()) {
      std::string s = res.get_ssid();
      if (s.empty()) continue;
      int rssi = res.get_rssi();
      bool lock = res.get_with_auth();
      auto it = std::find_if(entries.begin(), entries.end(), [&](const WifiEntry &e) { return e.ssid == s; });
      if (it == entries.end()) {
        entries.push_back({s, rssi, lock});
      } else if (rssi > it->rssi) {
        it->rssi = rssi;
        it->lock = lock;
      }
    }
  }

  std::sort(entries.begin(), entries.end(), [](const WifiEntry &a, const WifiEntry &b) {
    return a.rssi > b.rssi;
  });

  std::string json = "[";
  for (size_t i = 0; i < entries.size(); i++) {
    if (i > 0) json += ",";
    json += "{\"ssid\":\"" + json_escape(entries[i].ssid) + "\",\"rssi\":" +
            std::to_string(entries[i].rssi) + ",\"lock\":" +
            (entries[i].lock ? "true" : "false") + "}";
  }
  json += "]";
  httpd_resp_set_type(req, "application/json");
  return httpd_resp_send(req, json.c_str(), json.size());
}

static esp_err_t handle_save(httpd_req_t *req) {
  int total = req->content_len;
  if (total <= 0 || total > 1024) {
    httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "Du lieu khong hop le");
    return ESP_OK;
  }
  std::string body(total, '\0');
  int received = 0;
  while (received < total) {
    int r = httpd_req_recv(req, &body[received], total - received);
    if (r <= 0) {
      httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "Loi doc du lieu");
      return ESP_OK;
    }
    received += r;
  }

  std::string name = CaptivePortal::sanitize_name(get_form_param(body, "name"));
  std::string disp = get_form_param(body, "disp");
  std::string ssid = get_form_param(body, "ssid");
  std::string psk = get_form_param(body, "psk");
  if (ssid.empty()) {
    httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "Vui long nhap ten Wi-Fi (SSID)");
    return ESP_OK;
  }

  CaptivePortal::save_device_name_nvs(name);
  CaptivePortal::save_device_display_nvs(disp);
  if (wifi::global_wifi_component != nullptr) {
    wifi::global_wifi_component->save_wifi_sta(ssid, psk);
  }
  global_preferences->sync();
  ESP_LOGI(TAG, "Saved portal config: name='%s', disp='%s', ssid='%s'", name.c_str(), disp.c_str(), ssid.c_str());

  httpd_resp_set_type(req, "text/plain; charset=utf-8");
  httpd_resp_send(req, "Đã lưu cấu hình! Thiết bị đang khởi động lại...", HTTPD_RESP_USE_STRLEN);
  if (global_captive_portal != nullptr) global_captive_portal->schedule_reboot(1000);
  return ESP_OK;
}

static esp_err_t handle_update(httpd_req_t *req) {
  int total = req->content_len;
  if (total <= 0) {
    httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "File firmware rong");
    return ESP_OK;
  }
  const esp_partition_t *part = esp_ota_get_next_update_partition(nullptr);
  if (part == nullptr) {
    httpd_resp_send_err(req, HTTPD_500_INTERNAL_SERVER_ERROR, "Khong tim thay phan vung OTA");
    return ESP_OK;
  }
  esp_ota_handle_t ota_handle = 0;
  esp_err_t err = esp_ota_begin(part, OTA_WITH_SEQUENTIAL_WRITES, &ota_handle);
  if (err != ESP_OK) {
    httpd_resp_send_err(req, HTTPD_500_INTERNAL_SERVER_ERROR, "Loi khoi tao OTA");
    return ESP_OK;
  }

  uint8_t buf[1024];
  int remaining = total;
  int timeouts = 0;
  bool first = true;
  while (remaining > 0) {
    int to_read = remaining < static_cast<int>(sizeof(buf)) ? remaining : static_cast<int>(sizeof(buf));
    int r = httpd_req_recv(req, reinterpret_cast<char *>(buf), to_read);
    if (r <= 0) {
      if (r == HTTPD_SOCK_ERR_TIMEOUT && ++timeouts <= 5) continue;
      esp_ota_abort(ota_handle);
      httpd_resp_send_err(req, HTTPD_500_INTERNAL_SERVER_ERROR, "Loi nhan du lieu OTA");
      return ESP_OK;
    }
    if (first) {
      first = false;
      if (buf[0] != 0xE9) {
        esp_ota_abort(ota_handle);
        httpd_resp_send_err(req, HTTPD_400_BAD_REQUEST, "File khong hop le (hay dung *.ota.bin)");
        return ESP_OK;
      }
    }
    if (esp_ota_write(ota_handle, buf, r) != ESP_OK) {
      esp_ota_abort(ota_handle);
      httpd_resp_send_err(req, HTTPD_500_INTERNAL_SERVER_ERROR, "Loi ghi flash OTA");
      return ESP_OK;
    }
    remaining -= r;
  }

  if (esp_ota_end(ota_handle) != ESP_OK || esp_ota_set_boot_partition(part) != ESP_OK) {
    httpd_resp_send_err(req, HTTPD_500_INTERNAL_SERVER_ERROR, "Loi xac thuc phan vung OTA");
    return ESP_OK;
  }

  ESP_LOGI(TAG, "Portal OTA update succeeded (%d bytes), rebooting", total);
  httpd_resp_set_type(req, "text/plain; charset=utf-8");
  httpd_resp_send(req, "Nạp firmware thành công! Đang khởi động lại...", HTTPD_RESP_USE_STRLEN);
  if (global_captive_portal != nullptr) global_captive_portal->schedule_reboot(1000);
  return ESP_OK;
}

void CaptivePortal::setup() {
  global_captive_portal = this;
  this->custom_name_ = load_device_name_nvs();
  this->display_name_ = load_device_display_nvs();
  std::string effective = this->custom_name_;
  if (effective.empty()) {
    uint8_t mac[6]{0};
    esp_read_mac(mac, ESP_MAC_WIFI_STA);
    char def[16];
    snprintf(def, sizeof(def), "dg-%02x%02x%02x", mac[3], mac[4], mac[5]);
    effective = def;
  }
  std::string effective_disp = this->display_name_.empty() ? effective : this->display_name_;
  // Copy to persistent member buffers because ESPHome 2026.11.1 pre_setup stores char* pointers.
  memset(this->name_buf_, 0, sizeof(this->name_buf_));
  strncpy(this->name_buf_, effective.c_str(), sizeof(this->name_buf_) - 1);
  memset(this->disp_buf_, 0, sizeof(this->disp_buf_));
  strncpy(this->disp_buf_, effective_disp.c_str(), sizeof(this->disp_buf_) - 1);
  App.pre_setup(this->name_buf_, strlen(this->name_buf_), this->disp_buf_, strlen(this->disp_buf_));
#ifdef USE_MQTT
  if (mqtt::global_mqtt_client != nullptr) {
    mqtt::global_mqtt_client->set_topic_prefix(effective);
    mqtt::global_mqtt_client->set_birth_message(mqtt::MQTTMessage{
        .topic = effective + "/status",
        .payload = "online",
        .qos = 0,
        .retain = true,
    });
    mqtt::global_mqtt_client->set_last_will(mqtt::MQTTMessage{
        .topic = effective + "/status",
        .payload = "offline",
        .qos = 0,
        .retain = true,
    });
  }
#endif
  ESP_LOGI(TAG, "Applied device name: %s (display: %s)", this->name_buf_, this->disp_buf_);
}

void CaptivePortal::dump_config() {
  ESP_LOGCONFIG(TAG, "Custom Captive Portal:");
  ESP_LOGCONFIG(TAG, "  Device Name: %s",
                this->custom_name_.empty() ? "(default dg-<mac>)" : this->custom_name_.c_str());
}

void CaptivePortal::schedule_reboot(uint32_t delay_ms) {
  this->reboot_at_ms_.store(millis() + delay_ms, std::memory_order_relaxed);
  this->reboot_pending_.store(true, std::memory_order_release);
}

void CaptivePortal::start() {
  if (this->active_) return;
  httpd_config_t cfg = HTTPD_DEFAULT_CONFIG();
  cfg.max_uri_handlers = 10;
  cfg.uri_match_fn = httpd_uri_match_wildcard;
  if (httpd_start(&this->httpd_, &cfg) == ESP_OK) {
    static const httpd_uri_t u_root = {"/", HTTP_GET, handle_root, nullptr};
    static const httpd_uri_t u_info = {"/info.json", HTTP_GET, handle_info, nullptr};
    static const httpd_uri_t u_wifi = {"/wifis.json", HTTP_GET, handle_wifis, nullptr};
    static const httpd_uri_t u_save = {"/save", HTTP_POST, handle_save, nullptr};
    static const httpd_uri_t u_upd = {"/update", HTTP_POST, handle_update, nullptr};
    static const httpd_uri_t u_any = {"/*", HTTP_GET, handle_redirect, nullptr};
    httpd_register_uri_handler(this->httpd_, &u_root);
    httpd_register_uri_handler(this->httpd_, &u_info);
    httpd_register_uri_handler(this->httpd_, &u_wifi);
    httpd_register_uri_handler(this->httpd_, &u_save);
    httpd_register_uri_handler(this->httpd_, &u_upd);
    httpd_register_uri_handler(this->httpd_, &u_any);
  }

  // Minimal non-blocking UDP DNS responder (port 53 -> 192.168.4.1)
  this->dns_fd_ = lwip_socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if (this->dns_fd_ >= 0) {
    int yes = 1;
    lwip_setsockopt(this->dns_fd_, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in addr {};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(53);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    if (lwip_bind(this->dns_fd_, reinterpret_cast<struct sockaddr *>(&addr), sizeof(addr)) < 0) {
      lwip_close(this->dns_fd_);
      this->dns_fd_ = -1;
    }
  }
  this->active_ = true;
  if (wifi::global_wifi_component != nullptr && wifi::global_wifi_component->get_scan_result().empty()) {
    wifi::global_wifi_component->start_scanning();
  }
  ESP_LOGI(TAG, "Custom Captive Portal started at http://192.168.4.1");
}

void CaptivePortal::end() {
  if (!this->active_) return;
  if (this->httpd_ != nullptr) {
    httpd_stop(this->httpd_);
    this->httpd_ = nullptr;
  }
  if (this->dns_fd_ >= 0) {
    lwip_close(this->dns_fd_);
    this->dns_fd_ = -1;
  }
  this->active_ = false;
  ESP_LOGI(TAG, "Custom Captive Portal stopped (RAM freed)");
}

void CaptivePortal::poll_dns_() {
  if (this->dns_fd_ < 0) return;
  uint8_t buf[256];
  struct sockaddr_in client {};
  socklen_t clen = sizeof(client);
  int len = lwip_recvfrom(this->dns_fd_, buf, sizeof(buf) - 16, MSG_DONTWAIT,
                          reinterpret_cast<struct sockaddr *>(&client), &clen);
  if (len < 17 || (buf[2] & 0x80) != 0) return;
  uint16_t qdcount = (static_cast<uint16_t>(buf[4]) << 8) | buf[5];
  if (qdcount == 0) return;
  int pos = 12;
  while (pos < len && buf[pos] != 0) {
    uint8_t lbl = buf[pos];
    if ((lbl & 0xC0) != 0 || pos + 1 + lbl >= len) return;
    pos += 1 + lbl;
  }
  if (pos + 5 > len || buf[pos] != 0) return;
  // Build minimal DNS A-record response pointing to 192.168.4.1
  buf[2] = 0x81;  // Response, recursion desired
  buf[3] = 0x80;  // Recursion available
  buf[6] = 0x00;
  buf[7] = 0x01;  // 1 answer
  buf[8] = 0x00;
  buf[9] = 0x00;
  buf[10] = 0x00;
  buf[11] = 0x00;
  int p = len;
  const uint8_t ans[16] = {
      0xC0, 0x0C,              // Pointer to QNAME
      0x00, 0x01,              // Type A
      0x00, 0x01,              // Class IN
      0x00, 0x00, 0x00, 0x3C,  // TTL 60s
      0x00, 0x04,              // RDLENGTH 4
      192, 168, 4, 1           // 192.168.4.1
  };
  memcpy(buf + p, ans, sizeof(ans));
  lwip_sendto(this->dns_fd_, buf, p + sizeof(ans), 0,
              reinterpret_cast<struct sockaddr *>(&client), clen);
}

void CaptivePortal::loop() {
  if (this->reboot_pending_.load(std::memory_order_acquire) &&
      static_cast<int32_t>(millis() - this->reboot_at_ms_.load(std::memory_order_relaxed)) >= 0) {
    this->reboot_pending_.store(false, std::memory_order_release);
    App.safe_reboot();
    return;
  }
  if (wifi::global_wifi_component == nullptr) return;
  bool ap_needed = wifi::global_wifi_component->has_ap() && !wifi::global_wifi_component->is_connected();
  if (ap_needed) {
    if (!this->active_) this->start();
    this->poll_dns_();
  } else if (this->active_) {
    this->end();
  }
}

}  // namespace captive_portal
}  // namespace esphome
