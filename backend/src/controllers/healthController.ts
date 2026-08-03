import { Request, Response } from 'express';
import { config } from '../config';
import { pingDatabase } from '../config/database';
import { getRedisClient, pingRedis } from '../config/redis';

let shuttingDown = false;

export const setShuttingDown = (value: boolean): void => {
  shuttingDown = value;
};

const withTimeout = async <T>(probe: Promise<T>, timeoutMs: number): Promise<T> => {
  let timer: NodeJS.Timeout | undefined;
  try {
    return await Promise.race([
      probe,
      new Promise<T>((_resolve, reject) => {
        timer = setTimeout(() => reject(new Error('探测超时')), timeoutMs);
      }),
    ]);
  } finally {
    if (timer) clearTimeout(timer);
  }
};

const probeDependencies = async () => {
  getRedisClient();
  const [mongodb, redis] = await Promise.all([
    withTimeout(pingDatabase(), 3000).catch(() => false),
    withTimeout(pingRedis(), 3000).catch(() => false),
  ]);
  return { mongodb, redis };
};

// 存活探针：进程存活即返回 200，与依赖状态无关
export const livenessCheck = (req: Request, res: Response): void => {
  res.status(200).json({
    status: 'ok',
    timestamp: new Date().toISOString(),
  });
};

// 就绪探针：真实探测 MongoDB 与 Redis，任一不可用或正在停机即返回 503
export const readinessCheck = async (req: Request, res: Response): Promise<void> => {
  if (shuttingDown) {
    res.status(503).json({
      status: 'shutting_down',
      timestamp: new Date().toISOString(),
    });
    return;
  }

  const deps = await probeDependencies();
  const ready = deps.mongodb && deps.redis;

  res.status(ready ? 200 : 503).json({
    status: ready ? 'ok' : 'degraded',
    dependencies: {
      mongodb: deps.mongodb ? 'up' : 'down',
      redis: deps.redis ? 'up' : 'down',
    },
    timestamp: new Date().toISOString(),
  });
};

// 综合健康信息：始终返回 200，附带依赖探测结果
export const healthCheck = async (req: Request, res: Response): Promise<void> => {
  const deps = await probeDependencies();

  res.status(200).json({
    status: deps.mongodb && deps.redis ? 'ok' : 'degraded',
    dependencies: {
      mongodb: deps.mongodb ? 'up' : 'down',
      redis: deps.redis ? 'up' : 'down',
    },
    timestamp: new Date().toISOString(),
    environment: config.nodeEnv,
  });
};
