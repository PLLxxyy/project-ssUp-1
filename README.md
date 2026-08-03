# 在线考试系统

功能完善的在线考试系统，支持题库管理、智能组卷、在线答题和自动阅卷。

## 项目主要功能

- **题库管理**：支持单选题、多选题、判断题、填空题、简答题等多种题型；支持按学科、知识点、难度分类管理；支持 Excel 批量导入题目
- **智能组卷**：支持手动选题和自动组卷两种模式；自动组卷根据学科、知识点覆盖、难度分布和题量要求智能生成试卷
- **在线考试**：倒计时功能、题目导航栏快速跳转、题目标记、考试结束前5分钟自动提醒、时间到自动提交
- **自动阅卷**：客观题自动评分，主观题支持教师手动批改，自动汇总成绩并生成成绩报告
- **防作弊机制**：浏览器切屏检测并记录次数、随机打乱题目顺序和选项顺序、禁止复制粘贴操作
- **成绩分析**：自动生成成绩分析报告，包含平均分、最高分、最低分、及格率、分数段分布直方图
- **错题回顾**：考试结束后查看答卷与正确答案对照，错题自动加入个人错题本，支持按知识点归类复习

## 快速启动方式

### Docker Compose 一键部署

```bash
docker compose up -d
```

服务启动后，访问前端地址：`http://localhost:23001`

### 初始化数据

首次启动后，需要初始化数据库数据：

```bash
# 进入后端容器
docker exec -it exam-system-backend sh

# 执行种子脚本
npm run seed
```

## 本地开发方式

### 环境要求

- Node.js >= 20
- MongoDB >= 7
- Redis >= 7

### 启动后端

```bash
cd backend

# 安装依赖
npm install

# 复制环境变量文件
cp .env.example .env

# 启动开发服务器
npm run dev
```

后端服务地址：`http://localhost:3003`

### 启动前端

```bash
cd frontend

# 安装依赖
npm install

# 启动开发服务器
npm run dev
```

前端服务地址：`http://localhost:3000`

### 初始化数据

```bash
cd backend
npm run seed
```

> 种子脚本是**幂等**的：重复执行不会重复创建账号 / 题目 / 考试，也不会清空已有的考试记录与错题本，可安全地多次运行。

## 健康检查与运维

后端提供分离的存活探针与就绪探针，供容器编排 / 负载均衡使用：

| 端点 | 说明 | 行为 |
|------|------|------|
| `GET /api/health/live` | 存活探针（liveness） | 只要进程能响应即返回 `200`，不探测外部依赖，避免依赖抖动时被误杀 |
| `GET /api/health/ready` | 就绪探针（readiness） | 真实 ping MongoDB 与 Redis，任一不可用返回 `503` 并在 `dependencies` 中标注 `up`/`down` |
| `GET /api/health` | 兼容旧版本的存活探针别名 | 同 `/api/health/live` |

**依赖降级**：MongoDB 或 Redis 不可用时进程不会退出，而是持续在后台重连，就绪探针如实反映依赖状态。

**优雅停机**：收到 `SIGTERM` / `SIGINT` 后，先停止接收新请求，等待在途请求处理完成，再关闭数据库与缓存连接后退出（带 10s 超时兜底）。

## 测试与 CI

在项目根目录执行统一测试命令，覆盖前端构建、后端类型检查、健康检查与幂等冒烟用例：

```bash
# 首次运行前安装依赖
npm run install:all

# 统一测试
npm test
```

`npm test` 依次执行：

1. **前端构建**（`frontend` 的 `next build`）
2. **后端类型检查**（`backend` 的 `tsc --noEmit`）
3. **健康检查冒烟用例**：验证依赖不可用时就绪探针返回 503 且进程不退出
4. **幂等冒烟用例**：使用内存版 MongoDB 验证重复种子不重复建数据、不清空考试记录与错题本

CI 通过 GitHub Actions（[.github/workflows/ci.yml](.github/workflows/ci.yml)）在 push 与 PR 时自动运行上述全部检查。

## 访问地址

| 服务 | 地址 | 备注 |
|------|------|------|
| 前端 | http://localhost:23001 | Docker 部署 |
| 后端 | http://localhost:23002 | API 服务 |
| MongoDB | mongodb://localhost:23003 | 数据库 |
| Redis | redis://localhost:23004 | 缓存服务 |

## 演示账号

| 角色 | 邮箱 | 密码 |
|------|------|------|
| 教师 | teacher@example.com | teacher123456 |
| 学生 | student@example.com | student123456 |

## 技术栈

| 类别 | 技术 | 版本 |
|------|------|------|
| 前端框架 | Next.js | 14.x |
| 前端样式 | Tailwind CSS | 3.x |
| 前端图表 | Chart.js + react-chartjs-2 | 4.x |
| 状态管理 | Zustand | 4.x |
| HTTP 客户端 | Axios | 1.x |
| 后端框架 | Express | 4.x |
| 后端语言 | TypeScript | 5.x |
| 数据库 | MongoDB | 7.x |
| ODM | Mongoose | 8.x |
| 缓存 | Redis | 7.x |
| 认证 | JWT | 9.x |
| Excel 处理 | xlsx | 0.18.x |
| 容器化 | Docker / Docker Compose | - |
| Web 服务器 | Nginx | - |

## 项目目录结构

```
在线考试系统/
├── backend/                    # 后端项目
│   ├── src/
│   │   ├── config/            # 配置文件
│   │   │   ├── index.ts       # 环境变量配置
│   │   │   ├── database.ts    # 数据库连接
│   │   │   └── redis.ts       # Redis 连接
│   │   ├── controllers/       # 控制器
│   │   │   ├── authController.ts
│   │   │   ├── questionController.ts
│   │   │   ├── examController.ts
│   │   │   ├── examRecordController.ts
│   │   │   └── wrongQuestionController.ts
│   │   ├── middleware/        # 中间件
│   │   │   ├── auth.ts
│   │   │   └── errorHandler.ts
│   │   ├── models/            # 数据模型
│   │   │   ├── User.ts
│   │   │   ├── Question.ts
│   │   │   ├── Exam.ts
│   │   │   ├── ExamRecord.ts
│   │   │   └── WrongQuestion.ts
│   │   ├── routes/            # 路由
│   │   │   ├── authRoutes.ts
│   │   │   ├── questionRoutes.ts
│   │   │   ├── examRoutes.ts
│   │   │   ├── examRecordRoutes.ts
│   │   │   ├── wrongQuestionRoutes.ts
│   │   │   └── index.ts
│   │   ├── types/             # 类型定义
│   │   ├── utils/             # 工具函数
│   │   ├── app.ts             # Express 应用
│   │   ├── index.ts           # 入口文件
│   │   └── seed.ts            # 种子数据
│   ├── package.json
│   ├── tsconfig.json
│   └── Dockerfile
├── frontend/                   # 前端项目
│   ├── src/
│   │   ├── app/               # 页面路由
│   │   │   ├── login/
│   │   │   ├── questions/
│   │   │   ├── exams/
│   │   │   ├── wrong-questions/
│   │   │   ├── page.tsx
│   │   │   ├── layout.tsx
│   │   │   └── globals.css
│   │   ├── components/        # 组件
│   │   │   ├── Layout.tsx
│   │   │   └── ProtectedRoute.tsx
│   │   ├── lib/               # 工具库
│   │   │   └── api.ts         # API 客户端
│   │   ├── store/             # 状态管理
│   │   │   └── authStore.ts
│   │   ├── types/             # 类型定义
│   │   └── utils/             # 工具函数
│   ├── package.json
│   ├── tsconfig.json
│   ├── tailwind.config.js
│   ├── postcss.config.js
│   ├── next.config.js
│   ├── nginx.conf
│   └── Dockerfile
├── docker-compose.yml          # Docker 编排
├── .env.example               # 环境变量示例
└── README.md
```

## 环境变量说明

### 后端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `PORT` | 后端服务端口 | 3003 |
| `NODE_ENV` | 运行环境 | development |
| `MONGODB_URI` | MongoDB 连接字符串 | mongodb://localhost:27017/exam_system |
| `REDIS_URL` | Redis 连接地址 | redis://localhost:6379 |
| `JWT_SECRET` | JWT 签名密钥 | - |
| `JWT_EXPIRES_IN` | JWT 过期时间 | 7d |
| `CORS_ORIGIN` | CORS 允许来源 | http://localhost:3000 |
| `UPLOAD_DIR` | 文件上传目录 | ./uploads |
| `DEFAULT_TEACHER_EMAIL` | 默认教师邮箱 | teacher@example.com |
| `DEFAULT_TEACHER_PASSWORD` | 默认教师密码 | teacher123456 |
| `DEFAULT_STUDENT_EMAIL` | 默认学生邮箱 | student@example.com |
| `DEFAULT_STUDENT_PASSWORD` | 默认学生密码 | student123456 |

### 前端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `NEXT_PUBLIC_API_BASE_URL` | API 基础地址 | http://localhost:3003 |

## Docker 部署说明

### 端口映射

| 服务 | 容器端口 | 主机端口（默认） | 可配置变量 |
|------|----------|----------|----------|
| frontend (Nginx) | 80 | 23001 | `FRONTEND_PORT` |
| backend | 3003 | 23002 | `BACKEND_PORT` |
| MongoDB | 27017 | 23003 | `MONGODB_PORT` |
| Redis | 6379 | 23004 | `REDIS_PORT` |

> 各服务对外端口均已参数化，默认值沿用上表。可通过环境变量或 `--env-file` 覆盖。

### 参数化与多副本部署

部署栈支持在**同一主机并行运行多个独立副本**。容器名 / 卷名 / 网络名均由 `STACK_NAME` 参数化区分（默认 `exam-system`），对外端口由 `*_PORT` 变量参数化：

| 变量 | 说明 | 默认值 |
|------|------|--------|
| `STACK_NAME` | 副本标识，用于区分容器名 / 卷名 / 网络名 | `exam-system` |
| `FRONTEND_PORT` / `BACKEND_PORT` / `MONGODB_PORT` / `REDIS_PORT` | 各服务对外端口 | `23001` / `23002` / `23003` / `23004` |

**单副本启动方式保持不变**（默认名称与端口）：

```bash
docker compose up -d
```

**双副本并行启动**（副本 A 与 副本 B，两者容器 / 卷 / 网络 / 端口完全隔离，数据互不干扰）：

```bash
# 同时构建并启动两个副本
./deploy/dual-up.sh

# 停止两个副本（保留数据卷）
./deploy/dual-up.sh down

# 停止两个副本并清除数据卷
./deploy/dual-up.sh down -v
```

两个副本的配置分别位于 [deploy/instance-a.env](deploy/instance-a.env) 与 [deploy/instance-b.env](deploy/instance-b.env)：

| 副本 | STACK_NAME | 前端 | 后端 | MongoDB | Redis |
|------|-----------|------|------|---------|-------|
| A | `exam-system-a` | 23001 | 23002 | 23003 | 23004 |
| B | `exam-system-b` | 24001 | 24002 | 24003 | 24004 |

如需手动以自定义副本启动，可直接传入环境变量与独立 project 名：

```bash
STACK_NAME=exam-system-c FRONTEND_PORT=25001 BACKEND_PORT=25002 \
MONGODB_PORT=25003 REDIS_PORT=25004 \
docker compose -p exam-system-c up -d
```

### 双副本部署回归（一键可重复）

[deploy/regression.sh](deploy/regression.sh) 将双副本部署验证固化为可一键重复执行的回归，完整跑通：**构建前后端镜像 → 同机同时启动两个副本 → 两副本就绪检查均 HTTP 200 → 校验数据卷各自独立** → 自动清理。任一步失败即非 0 退出并定位到具体环节。

```bash
# 完整回归（构建 + 启动 + 就绪校验 + 数据独立校验 + 清理）
npm run test:deploy

# 或直接执行脚本；调试时可用 KEEP_UP=1 校验通过后保留两副本运行
KEEP_UP=1 ./deploy/regression.sh
```

该回归使用独立的 `exam-reg-a` / `exam-reg-b` 前缀与 25001-25004 / 26001-26004 端口，与常规单/双副本部署互不冲突，并已纳入 CI（[.github/workflows/ci.yml](.github/workflows/ci.yml) 的 `deploy-regression` 任务）。

### 数据卷

数据卷名称随 `STACK_NAME` 参数化，保证各副本数据独立持久化：

| 数据卷名称 | 用途 |
|------------|------|
| `${STACK_NAME}-mongodb-data` | MongoDB 数据持久化 |
| `${STACK_NAME}-redis-data` | Redis 数据持久化 |
| `${STACK_NAME}-backend-uploads` | 后端上传文件 |

### 服务依赖

- backend 依赖 mongodb 和 redis 健康检查通过后启动
- frontend 依赖 backend 启动

### 常用 Docker 命令

```bash
# 启动所有服务
docker compose up -d

# 查看服务状态
docker compose ps

# 查看日志
docker compose logs -f [服务名]

# 停止服务
docker compose down

# 停止服务并清除数据
docker compose down -v

# 重新构建镜像并启动
docker compose up -d --build
```

### 常见问题

**Q: 启动后无法访问前端？**

A: 检查前端容器是否正常运行：`docker compose ps`，查看日志：`docker compose logs frontend`

**Q: 后端无法连接数据库？**

A: 检查 MongoDB 容器是否健康：`docker inspect exam-system-mongodb | grep -A 5 Health`

**Q: 登录时提示 401 未授权？**

A: 确认已执行种子脚本初始化数据：`docker exec -it exam-system-backend npm run seed`

**Q: 前端无法调用后端 API？**

A: 检查 Nginx 反向代理配置是否正确，确保请求 `/api/*` 路径被正确转发到 backend 服务

## License

MIT License
