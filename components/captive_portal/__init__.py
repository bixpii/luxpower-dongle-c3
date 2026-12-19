import esphome.codegen as cg
import esphome.config_validation as cv
from esphome.components.esp32 import include_builtin_idf_component
from esphome.const import CONF_ID

AUTO_LOAD = ["wifi"]
DEPENDENCIES = ["wifi"]

captive_portal_ns = cg.esphome_ns.namespace("captive_portal")
CaptivePortal = captive_portal_ns.class_("CaptivePortal", cg.Component)

CONFIG_SCHEMA = cv.Schema(
    {
        cv.GenerateID(): cv.declare_id(CaptivePortal),
    }
).extend(cv.COMPONENT_SCHEMA)


async def to_code(config):
    cg.add_define("USE_CAPTIVE_PORTAL")
    include_builtin_idf_component("esp_http_server")
    include_builtin_idf_component("app_update")
    var = cg.new_Pvariable(config[CONF_ID])
    await cg.register_component(var, config)
