# 脱敏检查清单

本仓库面向公开/共享，以下内容**不得出现**（创建者与维护者须遵守）：

- 设备 root 口令（用 `<password>` 或环境变量 `ROOT_PASSWORD` 代替）
- 内部/私有代理地址、IP（用 `PROXY` 环境变量、`http://<proxy>:<port>` 占位）
- WSL 用户名、本机绝对路径（用相对路径或占位符）
- 任何 token、密钥、凭据文件

当前已脱敏项：
- `docs/BUILD.md`：代理写为 `http://<your-proxy>:<port>`
- `README.md`：root 口令写为"见交付说明（不在本仓库记录）"
- 旧历史文档（doornet1-*.md）中如含代理地址，未纳入本仓库；如需纳入须先脱敏。
