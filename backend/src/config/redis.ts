import Redis from 'ioredis';
import { config } from './index';
import { HealthStatus } from './database';

let redisClient: Redis | null = null;

const MAX_RETRY_DELAY = 5000;

export const getRedisClient = (): Redis => {
  if (!redisClient) {
    redisClient = new Redis(config.redisUrl, {
      lazyConnect: false,
      maxRetriesPerRequest: null,
      enableOfflineQueue: true,
      retryStrategy: (times) => {
        const delay = Math.min(times * 500, MAX_RETRY_DELAY);
        return delay;
      },
      reconnectOnError: (err) => {
        const targetError = 'READONLY';
        if (err.message.includes(targetError)) {
          return 2;
        }
        return true;
      },
    });

    redisClient.on('connect', () => {
      console.log('Redis 连接成功');
    });

    redisClient.on('ready', () => {
      console.log('Redis 就绪');
    });

    redisClient.on('error', (err) => {
      console.error('Redis 错误（服务降级运行）:', err.message);
    });

    redisClient.on('close', () => {
      console.warn('Redis 连接关闭，将自动重连');
    });
  }

  return redisClient;
};

export const checkRedisHealth = async (): Promise<HealthStatus> => {
  const client = redisClient;
  if (!client) {
    return { status: 'down', error: 'redis client not initialized' };
  }

  const status = client.status;
  if (status !== 'ready') {
    return { status: 'down', error: `redis status=${status}` };
  }

  const start = Date.now();
  try {
    const pong = await client.ping();
    if (pong !== 'PONG') {
      return { status: 'down', error: `unexpected ping response: ${pong}` };
    }
    return { status: 'up', latencyMs: Date.now() - start };
  } catch (error) {
    return {
      status: 'down',
      error: error instanceof Error ? error.message : String(error),
    };
  }
};

export const disconnectRedis = async (): Promise<void> => {
  if (redisClient) {
    const client = redisClient;
    redisClient = null;
    try {
      if (client.status === 'end') {
        return;
      }
      await client.quit();
    } catch (err) {
      console.warn('Redis quit 失败，强制断开:', err);
      client.disconnect();
    }
    console.log('Redis 连接已关闭');
  }
};
