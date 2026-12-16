# 参与 OpenSkydive 开发

按[快速开始](README.md#快速开始)准备环境。在项目根目录运行 `make app-debug` 构建调试版，`make test` 运行完整测试。也可以用 `make test-swift` 或 `make test-python` 单独验证一端。

## 修改客户端或服务

- [Swift 客户端](app/Sources)负责界面、采集、输入和中止操作。[Python 服务](src/openskydive)负责任务调度、模型调用和风险检查。
- 测试使用合成画面、[脚本模型](src/openskydive/providers/fake.py)和模拟传输，不调用真实服务或向桌面发送输入。
- 保留预演、风险检查和紧急停止逻辑。新增输入操作须经对应执行器处理。
- 日志只写本地。请勿提交密钥、私人截图或真实运行记录。新增依赖须锁定版本并说明用途。

## 接入模型

1. 按 [Provider 接口](src/openskydive/providers/base.py)实现适配器，使用 `httpx` 直接调用服务，记录耗时并过滤错误中的密钥。
2. 在[模型注册表](src/openskydive/providers/__init__.py)登记别名，按需在[配置](src/openskydive/config.py)里指定密钥环境变量名和服务地址。
3. 若要在应用里显示该模型，更新[客户端模型列表](app/Sources/OpenSkydiveCore/BrainLaunch.swift)，并补充[模拟流式响应测试](tests/test_providers.py)。

接入判断模型时，实现 [Decider 接口](src/openskydive/decide/base.py)，在[判断模型注册表](src/openskydive/decide/__init__.py)登记，并用模拟传输测试。
