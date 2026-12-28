# XxMesh

导入 [XxMesh](https://github.com/xxxpush/xxmesh) 控制端和 LuCI，同时导入
[xxmesh-agent](https://github.com/xxxpush/xxmesh-agent) 受控端，均跟踪上游 `main` 分支。
默认编入全部控制端协议，同时编入受控端 `zmesh-agent`。

在目标配置的 `ADD_RECIPES` 中加入 `xxmesh`，或使用 `recipe_config` 启用。
此 recipe 与现有 `zmesh` 使用相同的包名且互斥，不能同时启用；若目标已启用
`zmesh`，需从 `ADD_RECIPES` 移除 `zmesh` 或加入 `DISABLE_RECIPES=zmesh`。
首次安装的 XxMesh 配置默认关闭；从旧 `zte_mesh` 迁移配置时不继承其启用状态，
已有的 XxMesh 配置保留原来的状态。启用前确认桥接接口、SSID 和密码，停止其他
管理同一网络的 Mesh 控制器。XxMesh 启用并完成配置后可能修改本机无线配置及重载 Wi-Fi。

上游协议兼容性依赖设备、驱动和固件；实际互通和漫游效果需要使用目标设备验证。
