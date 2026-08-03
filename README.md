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

服务启动后，访问前端地址：`http://localhost:24001`

> 不设置 `INSTANCE_ID` 即为原单副本模式，容器名、卷名、网络名与对外端口保持不变。

### 初始化数据

首次启动后，需要初始化数据库数据：

```bash
# 单副本
docker exec -it exam-system-backend npm run seed

# 多副本（将 1 替换为对应的副本 ID）
docker exec -it exam-system-backend-1 npm run seed
# 或使用脚本
./scripts/dual-instance.sh seed 1
```

## 同主机多副本部署

部署栈支持在同一台主机上并行运行多个**完全独立**的副本。副本通过 `INSTANCE_ID` 环境变量区分，容器名、数据卷、网络都会自动带上该后缀；各服务对外端口可通过变量覆盖，默认值仍为 24001–24004。

### 可配置变量

| 变量 | 说明 | 默认值 |
|------|------|--------|
| `INSTANCE_ID` | 副本标识，作为容器名/卷名/网络名后缀；不设置时为原单副本 | 空（单副本） |
| `FRONTEND_PORT` | 前端对外端口 | 24001 |
| `BACKEND_PORT` | 后端对外端口 | 24002 |
| `MONGODB_PORT` | MongoDB 对外端口 | 24003 |
| `REDIS_PORT` | Redis 对外端口 | 24004 |
| `MONGO_ROOT_USER` / `MONGO_ROOT_PASSWORD` | MongoDB 账号 | admin / admin123 |
| `MONGO_DATABASE` | 数据库名 | exam_system |
| `JWT_SECRET` | JWT 密钥 | 内置默认值（生产请覆盖） |

示例见 [.env.instance.example](file:///Users/yu/仓库/GSB-0802/全栈-在线考试系统-工程化-1-工程化-1/TONY/.env.instance.example)。

### 启动单个额外副本

```bash
INSTANCE_ID=1 \
FRONTEND_PORT=25001 BACKEND_PORT=25002 MONGODB_PORT=25003 REDIS_PORT=25004 \
  docker compose up -d
```

### 一键启动双副本

仓库提供了 [scripts/dual-instance.sh](file:///Users/yu/仓库/GSB-0802/全栈-在线考试系统-工程化-1-工程化-1/TONY/scripts/dual-instance.sh)，会同时启动两个副本并等待就绪检查通过：

```bash
# 启动两个副本（实例1: 25001-25004，实例2: 25101-25104）
./scripts/dual-instance.sh start

# 查看状态与就绪检查
./scripts/dual-instance.sh status

# 查看某副本日志
./scripts/dual-instance.sh logs 1

# 初始化某副本数据
./scripts/dual-instance.sh seed 1

# 停止并移除两个副本
./scripts/dual-instance.sh stop
```

双副本默认端口规划：

| 服务 | 实例 1 | 实例 2 |
|------|--------|--------|
| 前端 | 25001 | 25101 |
| 后端 | 25002 | 25102 |
| MongoDB | 25003 | 25103 |
| Redis | 25004 | 25104 |

### 数据隔离

每个副本使用独立的命名数据卷（`exam-system-mongodb-data-<id>`、`exam-system-redis-data-<id>`、`exam-system-backend-uploads-<id>`）和独立的 Docker 网络，副本之间数据库、缓存、上传文件互不干扰；每个副本的后端通过 Docker 内部 DNS（`mongodb`、`redis`）连接各自的依赖。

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

后端服务地址：`http://localhost:24002`

### 启动前端

```bash
cd frontend

# 安装依赖
npm install

# 启动开发服务器
npm run dev
```

前端服务地址：`http://localhost:24001`

### 初始化数据

```bash
cd backend
npm run seed
```

## 访问地址

| 服务 | 地址 | 备注 |
|------|------|------|
| 前端 | http://localhost:24001 | Web 服务 |
| 后端 | http://localhost:24002 | API 服务 |
| MongoDB | mongodb://localhost:24003 | 数据库 |
| Redis | redis://localhost:24004 | 缓存服务 |

## 演示账号

| 角色 | 邮箱 | 密码 |
|------|------|------|
| 教师 | teacher@example.com | teacher123456 |
| 学生 | student@example.com | student123456 |

## 生产级工程化能力

### 健康检查

后端提供两类探针，真实探测 MongoDB 与 Redis：

- `GET /api/health/live`：存活探针，进程存活即返回 `200`（依赖不可用时也不退出）。
- `GET /api/health/ready`：就绪探针，对 MongoDB 执行 `ping`、对 Redis 执行 `PING`，任一不可用返回 `503`，全部可用返回 `200`。
- `GET /api/health`：汇总状态，依赖异常时返回 `503 degraded`。

当 MongoDB 或 Redis 不可用时，进程不会退出，会持续自动重连并以降级方式提供存活探针。

### 优雅停机

收到 `SIGTERM`/`SIGINT` 后：

1. 立即标记为关闭中，对新请求返回 `503` 并关闭空闲 Keep-Alive 连接；
2. 等待在途请求处理完毕（`server.close`）；
3. 依次关闭 MongoDB、Redis 连接；
4. 退出进程；超过 15 秒强制退出。

### 幂等初始化

`npm run seed` 可重复执行：

- 按邮箱 upsert 教师/学生账号，不重复建账号；
- 按题目内容 upsert 题目，不重复建题目；
- 按标题 upsert 考试；
- 不删除任何数据，考试记录与错题本始终保留。

### 统一测试与 CI

在仓库根目录执行：

```bash
npm test
```

该命令依次运行：后端类型检查 → 前端构建 → 后端冒烟测试（健康检查与幂等 seed）。CI 工作流位于 `.github/workflows/ci.yml`，在 MongoDB 与 Redis 服务容器中运行上述全部检查。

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
| `PORT` | 后端服务端口 | 24002 |
| `NODE_ENV` | 运行环境 | development |
| `MONGODB_URI` | MongoDB 连接字符串 | mongodb://admin:admin123@localhost:24003/exam_system?authSource=admin |
| `REDIS_URL` | Redis 连接地址 | redis://localhost:24004 |
| `JWT_SECRET` | JWT 签名密钥 | - |
| `JWT_EXPIRES_IN` | JWT 过期时间 | 7d |
| `CORS_ORIGIN` | CORS 允许来源 | http://localhost:24001 |
| `UPLOAD_DIR` | 文件上传目录 | ./uploads |
| `DEFAULT_TEACHER_EMAIL` | 默认教师邮箱 | teacher@example.com |
| `DEFAULT_TEACHER_PASSWORD` | 默认教师密码 | teacher123456 |
| `DEFAULT_STUDENT_EMAIL` | 默认学生邮箱 | student@example.com |
| `DEFAULT_STUDENT_PASSWORD` | 默认学生密码 | student123456 |

### 前端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `NEXT_PUBLIC_API_BASE_URL` | API 基础地址 | http://localhost:24002 |

## Docker 部署说明

### 端口映射

| 服务 | 容器端口 | 主机端口 |
|------|----------|----------|
| frontend (Next.js standalone) | 80 | 24001 |
| backend | 3003 | 24002 |
| MongoDB | 27017 | 24003 |
| Redis | 6379 | 24004 |

### 同主机多副本并行

部署栈支持在同一台主机上并行运行多个互不干扰的独立副本。容器名、卷名、网络名不再硬编码，而是由 `INSTANCE_ID`（副本标识）区分；对外端口由环境变量配置，默认值沿用单副本端口。

核心变量（均有默认值，单副本无需设置，详见 [.env.example](file:///Users/yu/仓库/GSB-0802/全栈-在线考试系统-工程化-1-工程化-1/TONY/.env.example)）：

| 变量 | 说明 | 默认值 |
|------|------|--------|
| `INSTANCE_ID` | 副本标识，作为容器名/卷名/网络名后缀；留空表示原单副本命名 | 空 |
| `COMPOSE_PROJECT_NAME` | Compose 项目名，不同副本必须不同以隔离资源 | exam-system |
| `FRONTEND_PORT` | 前端对外端口 | 24001 |
| `BACKEND_PORT` | 后端对外端口 | 24002 |
| `MONGODB_PORT` | MongoDB 对外端口 | 24003 |
| `REDIS_PORT` | Redis 对外端口 | 24004 |

当 `INSTANCE_ID=2` 时，容器名形如 `exam-system-frontend-2`、卷名形如 `exam-system-mongodb-data-2`、网络名 `exam-system-network-2`，与其他副本完全隔离，数据互不干扰。

**原单副本启动方式保持不变**（容器/卷/网络名与端口均与既有一致）：

```bash
docker compose up -d --build
```

#### 一键双实例

仓库内置两个实例的环境变量文件与启停脚本：

- 实例 1 [deploy/instance1.env](file:///Users/yu/仓库/GSB-0802/全栈-在线考试系统-工程化-1-工程化-1/TONY/deploy/instance1.env)：`INSTANCE_ID` 留空，端口 24001-24004（即原单副本命名与端口）
- 实例 2 [deploy/instance2.env](file:///Users/yu/仓库/GSB-0802/全栈-在线考试系统-工程化-1-工程化-1/TONY/deploy/instance2.env)：`INSTANCE_ID=2`，端口 25001-25004

```bash
# 同时启动两个副本（构建镜像并后台运行）
./deploy/up.sh deploy/instance1.env deploy/instance2.env

# 查看两个副本状态
./deploy/status.sh deploy/instance1.env deploy/instance2.env

# 分别初始化数据（幂等，可重复执行）
docker exec exam-system-backend node dist/seed.js
docker exec exam-system-backend-2 node dist/seed.js

# 停止两个副本（保留数据卷）
./deploy/down.sh deploy/instance1.env deploy/instance2.env

# 停止并清除副本 2 的数据卷
./deploy/down.sh deploy/instance2.env --volumes
```

| 副本 | INSTANCE_ID | 前端 | 后端就绪检查 | MongoDB | Redis |
|------|-------------|------|--------------|---------|-------|
| 实例 1 | （空，原名） | http://localhost:24001 | http://localhost:24002/api/health/ready | 24003 | 24004 |
| 实例 2 | `2` | http://localhost:25001 | http://localhost:25002/api/health/ready | 25003 | 25004 |

每个副本使用独立的 Docker 网络与命名卷，数据库、缓存、上传文件互不干扰；账号与题库需各自 `npm run seed` 初始化（种子脚本幂等，重复执行不会重复建账号/题目，也不清空考试记录与错题本）。

#### 手动启动任意副本

```bash
# 自定义副本标识与端口（参考 deploy/instance2.env 复制一份并修改）
docker compose --env-file deploy/instance2.env -p exam-system2 up -d --build

# 不设置 INSTANCE_ID 即原单副本方式，端口与命名完全不变
docker compose up -d --build
```

> 注意：每个副本必须使用互不冲突的对外端口；`-p <项目名>` 用于隔离 Compose 项目资源，与 `INSTANCE_ID` 配合保证容器、卷、网络不冲突。

#### 一键双副本回归

[scripts/dual-instance-regression.sh](file:///Users/yu/仓库/GSB-0802/全栈-在线考试系统-工程化-1-工程化-1/TONY/scripts/dual-instance-regression.sh) 将双副本部署验证固化为可重复执行的一键回归，包含 27 项断言：

```bash
# 运行回归（自动构建镜像、启动两副本、断言、结束自动清理）
./scripts/dual-instance-regression.sh

# 运行后保留容器便于排查
KEEP=1 ./scripts/dual-instance-regression.sh

# 仅清理回归实例
./scripts/dual-instance-regression.sh down
```

覆盖范围：

1. 前后端镜像构建成功；
2. 同机同时启动两个独立副本；
3. 两副本后端 `/api/health/ready` 直连均 200，且 `mongodb`/`redis` 均 `up`；
4. 两副本经**前端 `/api` 代理**访问后端均 200（live + ready + POST 登录链路）；
5. 两副本容器名、网络名、数据卷名各自独立，数据互不干扰；
6. 跨副本 JWT 不互通（副本2 token 访问副本1 返回 401）；
7. seed 幂等契约：第二次执行新增 0 条、账号/考试已存在跳过。

该回归同时在 GitHub Actions 的 `Dual-Instance Regression` 工作流（`.github/workflows/dual-instance.yml`）中自动执行。

### 数据卷

| 数据卷名称 | 用途 |
|------------|------|
| exam-system-mongodb-data | MongoDB 数据持久化 |
| exam-system-redis-data | Redis 数据持久化 |
| exam-system-backend-uploads | 后端上传文件 |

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
