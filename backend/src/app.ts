import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import { config } from './config';
import routes from './routes';
import { errorHandler, notFoundHandler } from './middleware/errorHandler';
import { pingDatabase } from './config/database';
import { pingRedis } from './config/redis';

const app = express();

app.use(helmet());

app.use(cors({
  origin: config.corsOrigin,
  credentials: true,
}));

app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

const limiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 1000,
  message: '请求过于频繁，请稍后再试',
});

app.use('/api', limiter);

// 存活探针（liveness）：只要进程能响应即视为存活，不探测外部依赖，
// 避免依赖抖动时被编排系统误杀。
app.get('/api/health/live', (req, res) => {
  res.json({
    status: 'ok',
    timestamp: new Date().toISOString(),
    environment: config.nodeEnv,
  });
});

// 就绪探针（readiness）：真实探测 MongoDB 与 Redis，任一不可用则返回 503，
// 表示暂不接收流量，但进程仍然存活、持续在后台重连。
app.get('/api/health/ready', async (req, res) => {
  const [mongo, redis] = await Promise.all([pingDatabase(), pingRedis()]);
  const ready = mongo && redis;

  res.status(ready ? 200 : 503).json({
    status: ready ? 'ok' : 'unavailable',
    timestamp: new Date().toISOString(),
    environment: config.nodeEnv,
    dependencies: {
      mongodb: mongo ? 'up' : 'down',
      redis: redis ? 'up' : 'down',
    },
  });
});

// 兼容旧路径：保留 /api/health 作为存活探针别名。
app.get('/api/health', (req, res) => {
  res.json({
    status: 'ok',
    timestamp: new Date().toISOString(),
    environment: config.nodeEnv,
  });
});

app.use('/api', routes);

app.use(notFoundHandler);

app.use(errorHandler);

export default app;
