#pragma once

#include <atomic>
#include <string>
#include "esphome/core/component.h"
#include "esp_http_server.h"

namespace esphome {
namespace captive_portal {

class CaptivePortal : public Component {
 public:
  ~CaptivePortal() { this->end(); }
  float get_setup_priority() const override { return 1000.0f; }
  void setup() override;
  void loop() override;
  void dump_config() override;

  void start();
  void end();
  bool is_active() const { return this->active_; }

  const std::string &get_custom_name() const { return this->custom_name_; }
  const std::string &get_display_name() const { return this->display_name_; }
  static std::string sanitize_name(const std::string &raw);
  static bool save_device_name_nvs(const std::string &name);
  static std::string load_device_name_nvs();
  static bool save_device_display_nvs(const std::string &disp);
  static std::string load_device_display_nvs();
  void schedule_reboot(uint32_t delay_ms = 1000);

 protected:
  void poll_dns_();

  std::string custom_name_;
  std::string display_name_;
  char name_buf_[32]{0};
  char disp_buf_[48]{0};
  bool active_{false};
  int dns_fd_{-1};
  httpd_handle_t httpd_{nullptr};
  std::atomic<bool> reboot_pending_{false};
  std::atomic<uint32_t> reboot_at_ms_{0};
};

extern CaptivePortal *global_captive_portal;

}  // namespace captive_portal
}  // namespace esphome
