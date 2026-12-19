# kenzok8 Honk

可选导入 `kenzok8/openwrt-honk` 的预编译核心及 LuCI 面板。上游提供 x86_64、aarch64 和 armv7 核心，其他架构不可用。

在设备配置中启用：

```ini
ADD_RECIPES=luci_app_honk_kenzok8
```

此 recipe 与现有 `luci_app_honk` 使用相同的核心包名，不能同时启用。如果设备或 recipe set 已启用旧版，还需加入：

```ini
DISABLE_RECIPES=luci_app_honk
```
