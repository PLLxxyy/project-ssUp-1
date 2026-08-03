import { Router, Request, Response } from 'express';
import { config } from '../config';
import { checkMongoHealth } from '../config/database';
import { checkRedisHealth } from '../config/redis';

const router = Router();

router.get('/live', (_req: Request, res: Response) => {
  res.status(200).json({
    status: 'alive',
    timestamp: new Date().toISOString(),
    uptime: process.uptime(),
    environment: config.nodeEnv,
  });
});

router.get('/ready', async (_req: Request, res: Response) => {
  const [mongo, redis] = await Promise.all([
    checkMongoHealth(),
    checkRedisHealth(),
  ]);

  const ready = mongo.status === 'up' && redis.status === 'up';

  res.status(ready ? 200 : 503).json({
    status: ready ? 'ready' : 'not_ready',
    timestamp: new Date().toISOString(),
    uptime: process.uptime(),
    checks: {
      mongodb: mongo,
      redis,
    },
  });
});

router.get('/', async (_req: Request, res: Response) => {
  const [mongo, redis] = await Promise.all([
    checkMongoHealth(),
    checkRedisHealth(),
  ]);

  const healthy = mongo.status === 'up' && redis.status === 'up';

  res.status(healthy ? 200 : 503).json({
    status: healthy ? 'ok' : 'degraded',
    timestamp: new Date().toISOString(),
    uptime: process.uptime(),
    environment: config.nodeEnv,
    checks: {
      mongodb: mongo,
      redis: redis,
    },
  });
});

export default router;
