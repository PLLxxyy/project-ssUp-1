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

服务启动后，访问前端地址：`http://localhost:21001`

### 初始化数据

首次启动后，需要初始化数据库数据（幂等，可重复执行）：

```bash
docker compose exec backend npm run seed:prod
```

### 多副本并行部署

同一主机上可同时运行多个相互独立的副本。容器、卷、网络均按 Compose 项目名（`-p`）自动隔离，对外端口通过环境变量配置：

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `FRONTEND_PORT` | 21001 | 前端对外端口 |
| `BACKEND_PORT` | 21002 | 后端对外端口 |
| `MONGODB_PORT` | 21003 | MongoDB 对外端口 |
| `REDIS_PORT` | 21004 | Redis 对外端口 |
| `CORS_ORIGIN` | http://localhost:21001 | 后端 CORS 来源 |

一键启动双副本（脚本位于 `scripts/`）：

```bash
# 副本1 使用默认端口 21001-21004，副本2 使用 22001-22004
./scripts/start-dual-instances.sh

# 停止双副本（保留数据卷）
./scripts/stop-dual-instances.sh
```

也可手动启动两个副本，各自使用不同项目名与端口：

```bash
# 构建共享镜像（只需一次）
docker compose build

# 副本 1（默认端口）
docker compose -p exam1 up -d

# 副本 2（独立端口段）
FRONTEND_PORT=25001 BACKEND_PORT=25002 MONGODB_PORT=25003 REDIS_PORT=25004 \
CORS_ORIGIN=http://localhost:25001 \
  docker compose -p exam2 up -d
```

启动后容器名形如 `exam1-backend-1`、`exam2-backend-1`，数据卷形如 `exam1_mongodb_data`、`exam2_mongodb_data`，网络形如 `exam1_exam-network`、`exam2_exam-network`，各副本数据库与缓存完全隔离。

### 双副本部署回归测试

`scripts/regression-dual-instance.sh` 是一键可重复执行的回归脚本，会完整执行：

1. 构建前后端镜像
2. 同机同时启动两个独立副本（自动分配空闲端口、独立子网、独立卷与网络）
3. 两副本存活/就绪探针均须返回 200，且 MongoDB/Redis 均 up
4. 严格执行数据初始化（退出码非 0 或输出异常即失败，**不再容错继续**）
5. 断言数据卷隔离：在副本 A 写入独有题目，副本 B 不可见；反之亦然；并通过直连 MongoDB/Redis 物理验证
6. 断言初始化幂等：二次 seed 不重复建数据、不清空考试记录与错题本
7. 无论成功失败均自动清理（`down -v`）

```bash
# 一键回归（也可通过 npm run test:dual 调用）
bash scripts/regression-dual-instance.sh

# 自定义端口段起点或子网（默认 31000 起、10.250.0.0/24 与 10.250.1.0/24）
PORT_BASE=41000 SUBNET_A=10.251.0.0/24 SUBNET_B=10.251.1.0/24 \
  bash scripts/regression-dual-instance.sh
```

该回归同样在 CI 的 `Dual-Instance Regression` 工作流中自动执行。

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

后端服务地址：`http://localhost:21002`

### 启动前端

```bash
cd frontend

# 安装依赖
npm install

# 启动开发服务器
npm run dev
```

前端服务地址：`http://localhost:21001`

### 初始化数据

```bash
cd backend
npm run seed
```

## 访问地址

| 服务 | 地址 | 备注 |
|------|------|------|
| 前端 | http://localhost:21001 | Docker 部署 |
| 后端 | http://localhost:21002 | API 服务 |
| MongoDB | mongodb://localhost:21003 | 数据库 |
| Redis | redis://localhost:21004 | 缓存服务 |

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
| 前端服务 | Next.js Server (Node) | - |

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
├── scripts/                    # 运维脚本
│   ├── start-dual-instances.sh # 启动双副本
│   └── stop-dual-instances.sh  # 停止双副本
├── docker-compose.yml          # Docker 编排
├── .env.example               # 环境变量示例
└── README.md
```

## 环境变量说明

### 后端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `PORT` | 后端服务端口 | 21002 |
| `NODE_ENV` | 运行环境 | development |
| `MONGODB_URI` | MongoDB 连接字符串 | mongodb://localhost:21003/exam_system |
| `REDIS_URL` | Redis 连接地址 | redis://localhost:21004 |
| `JWT_SECRET` | JWT 签名密钥 | - |
| `JWT_EXPIRES_IN` | JWT 过期时间 | 7d |
| `CORS_ORIGIN` | CORS 允许来源 | http://localhost:21001 |
| `UPLOAD_DIR` | 文件上传目录 | ./uploads |
| `DEFAULT_TEACHER_EMAIL` | 默认教师邮箱 | teacher@example.com |
| `DEFAULT_TEACHER_PASSWORD` | 默认教师密码 | teacher123456 |
| `DEFAULT_STUDENT_EMAIL` | 默认学生邮箱 | student@example.com |
| `DEFAULT_STUDENT_PASSWORD` | 默认学生密码 | student123456 |

### 前端环境变量

| 变量名 | 说明 | 默认值 |
|--------|------|--------|
| `NEXT_PUBLIC_API_BASE_URL` | API 基础地址 | http://localhost:21002 |

## Docker 部署说明

### 端口映射

| 服务 | 容器端口 | 主机端口 |
|------|----------|----------|
| frontend (Nginx) | 80 | 21001 |
| backend | 21002 | 21002 |
| MongoDB | 27017 | 21003 |
| Redis | 6379 | 21004 |

### 数据卷

| 数据卷名称（默认项目） | 用途 |
|------------|------|
| exam-system_mongodb_data | MongoDB 数据持久化 |
| exam-system_redis_data | Redis 数据持久化 |
| exam-system_backend_uploads | 后端上传文件 |

> 多副本部署时，卷名会自动加上项目名前缀（如 `exam1_mongodb_data`、`exam2_mongodb_data`），各副本数据互不干扰。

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

A: 检查 MongoDB 容器是否健康：`docker inspect $(docker compose ps -q mongodb) | grep -A 5 Health`

**Q: 登录时提示 401 未授权？**

A: 确认已执行种子脚本初始化数据：`docker compose exec backend npm run seed:prod`

**Q: 前端无法调用后端 API？**

A: 前端通过 Next.js rewrites 将 `/api/*` 转发到后端容器（`http://backend:21002`）。检查后端是否就绪：`curl -f http://localhost:<后端端口>/api/health/ready`，查看日志：`docker compose logs frontend`

## License

MIT License
