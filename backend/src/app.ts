import express, { Request, Response } from 'express';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import { config } from './config';
import routes from './routes';
import { errorHandler, notFoundHandler } from './middleware/errorHandler';
import { getHealthStatus } from './utils/health';

const app = express();

let isShuttingDown = false;

export const setShuttingDown = (value: boolean): void => {
  isShuttingDown = value;
};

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

app.use((req: Request, res: Response, next) => {
  if (isShuttingDown) {
    res.set('Connection', 'close');
    return res.status(503).json({
      success: false,
      message: '服务正在关闭，不再接受新请求',
    });
  }
  next();
});

app.get('/api/health/live', (req: Request, res: Response) => {
  res.status(200).json({
    status: 'alive',
    timestamp: new Date().toISOString(),
    uptime: process.uptime(),
  });
});

app.get('/api/health/ready', async (req: Request, res: Response) => {
  const health = await getHealthStatus(config.nodeEnv);
  const httpStatus = health.status === 'ok' ? 200 : 503;
  res.status(httpStatus).json(health);
});

app.get('/api/health', async (req: Request, res: Response) => {
  const health = await getHealthStatus(config.nodeEnv);
  const httpStatus = health.status === 'ok' ? 200 : 503;
  res.status(httpStatus).json(health);
});

app.use('/api', routes);

app.use(notFoundHandler);

app.use(errorHandler);

export default app;
