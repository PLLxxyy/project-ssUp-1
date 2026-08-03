import Redis from 'ioredis';
import { config } from './index';

let redisClient: Redis | null = null;

export const getRedisClient = (): Redis => {
  if (!redisClient) {
    redisClient = new Redis(config.redisUrl, {
      retryStrategy: (times) => Math.min(times * 1000, 10000),
    });

    redisClient.on('connect', () => {
      console.log('Redis 连接成功');
    });

    redisClient.on('error', (err) => {
      console.error('Redis 错误:', err);
    });

    redisClient.on('close', () => {
      console.warn('Redis 连接关闭');
    });
  }

  return redisClient;
};

export const pingRedis = async (): Promise<boolean> => {
  if (!redisClient || redisClient.status !== 'ready') {
    return false;
  }
  try {
    const result = await redisClient.ping();
    return result === 'PONG';
  } catch {
    return false;
  }
};

export const disconnectRedis = async (): Promise<void> => {
  if (redisClient) {
    const client = redisClient;
    redisClient = null;
    if (client.status === 'ready') {
      await Promise.race([
        client.quit(),
        new Promise<void>((resolve) => setTimeout(resolve, 2000)),
      ]);
    }
    client.disconnect();
    console.log('Redis 连接已关闭');
  }
};
