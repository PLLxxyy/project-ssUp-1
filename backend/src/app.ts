import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import { config } from './config';
import routes from './routes';
import { errorHandler, notFoundHandler } from './middleware/errorHandler';
import { healthCheck, livenessCheck, readinessCheck } from './controllers/healthController';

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

app.get('/api/health', healthCheck);
app.get('/api/health/live', livenessCheck);
app.get('/api/health/ready', readinessCheck);

app.use('/api', routes);

app.use(notFoundHandler);

app.use(errorHandler);

export default app;
