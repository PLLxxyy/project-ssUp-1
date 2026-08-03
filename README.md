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

服务启动后，访问前端地址：`http://localhost:22001`

### 同机多副本部署

部署栈以 Docker Compose 项目名（默认为 `exam-system`，可用 `-p` 或 `COMPOSE_PROJECT_NAME` 覆盖）作为副本标识，容器名、数据卷名、网络名均随项目名自动区分；各服务对外端口通过以下环境变量配置，默认值即单副本端口：

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `FRONTEND_PORT` | 前端对外端口 | 22001 |
| `BACKEND_PORT` | 后端对外端口 | 22002 |
| `MONGODB_PORT` | MongoDB 对外端口 | 22003 |
| `REDIS_PORT` | Redis 对外端口 | 22004 |

单副本启动方式保持不变（默认项目名与默认端口）：

```bash
docker compose up -d
```

同机并行启动第二个独立副本（数据卷、网络、端口完全隔离）：

```bash
FRONTEND_PORT=23001 BACKEND_PORT=23002 MONGODB_PORT=23003 REDIS_PORT=23004 \
  docker compose -p exam-system-2 up -d
```

两个副本互不影响，可分别执行 `docker compose [-p 项目名] down` 独立启停。

> 注意：容器/卷/网络名以项目名为前缀，同一台主机上多个工作区（或多人）部署时务必使用各自唯一的项目名（如 `-p exam-system-alice`），否则同名项目会互相顶替。

### 双副本部署回归

部署回归已固化为一键脚本（独立测试项目名 `exam-e2e-a/b` 与端口段 24001-24014，不影响正式部署，结束自动清理）：

```bash
npm run test:e2e
```

脚本依次校验：前后端镜像构建 → 同机并行启动两个副本 → 两副本后端就绪探针、前端页面、前端 `/api` 代理均 200 → 数据卷各自独立 → 仅初始化 A 时 B 为空、破坏 B 后 A 不受影响、Redis 键跨副本不可见。CI 中的 `e2e-multi-instance` 任务（`.github/workflows/ci.yml`）运行同一脚本。

### 初始化数据

首次启动后，需要初始化数据库数据（初始化脚本为幂等执行，可安全重复运行，不会重复创建账号与题目，也不会清空考试记录与错题本）：

```bash
# 在后端容器内执行种子脚本（幂等，可重复执行）
docker exec exam-system-backend-1 node dist/seed.js

# 第二副本同理，容器名带项目名前缀
docker exec exam-system-2-backend-1 node dist/seed.js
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

后端服务地址：`http://localhost:22002`

### 启动前端

```bash
cd frontend

# 安装依赖
npm install

# 启动开发服务器
npm run dev
```

前端服务地址：`http://localhost:22001`

### 初始化数据

```bash
cd backend
npm run seed
```

## 访问地址

| 服务 | 地址 | 备注 |
|------|------|------|
| 前端 | http://localhost:22001 | Docker 部署 |
| 后端 | http://localhost:22002 | API 服务 |
| MongoDB | mongodb://localhost:22003 | 数据库 |
| Redis | redis://localhost:22004 | 缓存服务 |

## 演示账号

| 角色 | 邮箱 | 密码 |
|------|------|------|
| 教师 | teacher@example.com | teacher123456 |
| 学生 | student@example.com | student123456 |

## 生产级工程化能力

### 健康检查

后端提供三个健康检查端点，真实探测 MongoDB 与 Redis：

| 端点 | 用途 | 行为 |
|------|------|------|
| `GET /api/health/live` | 存活探针 | 进程存活即返回 200，与依赖状态无关 |
| `GET /api/health/ready` | 就绪探针 | 真实 ping MongoDB 与 Redis，全部可用返回 200，任一不可用或正在停机返回 503 |
| `GET /api/health` | 综合健康信息 | 始终返回 200，附带各依赖的 up/down 状态 |

MongoDB 或 Redis 不可用时服务进入降级模式：进程不退出、持续后台重连，就绪探针如实返回 503。

### 优雅停机

收到 `SIGTERM` / `SIGINT` 信号后：先将就绪探针置为不可用并停止接收新连接，等待在途请求处理完成，然后依次关闭 MongoDB 与 Redis 连接再退出；超过 10 秒未完成则强制退出。

### 初始化数据幂等

`npm run seed` 幂等执行：已存在的账号（按邮箱）、题目（按内容）、考试（按标题）一律复用不重建；考试记录与错题本数据不受任何影响。

### 统一测试与 CI

```bash
# 在项目根目录执行统一测试
npm test
```

统一测试依次覆盖：后端 TypeScript 类型检查（`tsc --noEmit`）、健康检查与幂等冒烟用例（`node:test`，需要可达的 MongoDB 与 Redis，可用 `TEST_MONGODB_URI` / `TEST_REDIS_URL` 覆盖默认地址）、前端生产构建（`next build`）。

CI 已配置 GitHub Actions（`.github/workflows/ci.yml`），在 push / pull request 时自动以 MongoDB 7 与 Redis 7 服务容器运行同一套统一测试。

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
│   └── Dockerfile
├── docker-compose.yml          # Docker 编排
├── .env.example               # 环境变量示例
└── README.md
```

## 环境变量说明

### 后端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `PORT` | 后端服务端口 | 22002 |
| `NODE_ENV` | 运行环境 | development |
| `MONGODB_URI` | MongoDB 连接字符串 | mongodb://localhost:22003/exam_system |
| `REDIS_URL` | Redis 连接地址 | redis://localhost:22004 |
| `JWT_SECRET` | JWT 签名密钥 | - |
| `JWT_EXPIRES_IN` | JWT 过期时间 | 7d |
| `CORS_ORIGIN` | CORS 允许来源 | http://localhost:22001 |
| `UPLOAD_DIR` | 文件上传目录 | ./uploads |
| `DEFAULT_TEACHER_EMAIL` | 默认教师邮箱 | teacher@example.com |
| `DEFAULT_TEACHER_PASSWORD` | 默认教师密码 | teacher123456 |
| `DEFAULT_STUDENT_EMAIL` | 默认学生邮箱 | student@example.com |
| `DEFAULT_STUDENT_PASSWORD` | 默认学生密码 | student123456 |

### 前端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `NEXT_PUBLIC_API_BASE_URL` | API 基础地址 | http://localhost:22002 |

## Docker 部署说明

### 端口映射

| 服务 | 容器端口 | 主机端口（默认，可用环境变量覆盖） |
|------|----------|----------|
| frontend | 80 | 22001 (`FRONTEND_PORT`) |
| backend | 22002 | 22002 (`BACKEND_PORT`) |
| MongoDB | 27017 | 22003 (`MONGODB_PORT`) |
| Redis | 6379 | 22004 (`REDIS_PORT`) |

### 数据卷

| 数据卷名称 | 用途 |
|------------|------|
| `<项目名>_mongodb_data` | MongoDB 数据持久化 |
| `<项目名>_redis_data` | Redis 数据持久化 |
| `<项目名>_backend_uploads` | 后端上传文件 |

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

A: 确认已执行种子脚本初始化数据：`docker exec exam-system-backend-1 node dist/seed.js`

**Q: 前端无法调用后端 API？**

A: 确认后端容器正常运行且就绪检查通过：`curl http://localhost:22002/api/health/ready`；前端容器通过内置的 `/api` 反向代理转发到 backend 服务

## License

MIT License
