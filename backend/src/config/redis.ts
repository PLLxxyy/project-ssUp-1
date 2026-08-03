import Redis from 'ioredis';
import { config } from './index';

let redisClient: Redis | null = null;

/**
 * 获取 Redis 客户端（单例）。
 *
 * 生产级要求：依赖不可用时降级、进程不退出。ioredis 默认会无限重连，
 * 因此这里配置有限退避重连策略，并保持 lazy 行为——即使 Redis 暂时不可用，
 * 应用也能继续运行，就绪探针会反映真实缓存状态。
 */
export const getRedisClient = (): Redis => {
  if (!redisClient) {
    redisClient = new Redis(config.redisUrl, {
      // 保持自动重连，但对单次命令的入队做上限，避免请求无限挂起。
      maxRetriesPerRequest: 2,
      retryStrategy: (times: number) => {
        // 退避重连：最长 5s 一次，持续在后台重试，不放弃。
        return Math.min(times * 200, 5000);
      },
      reconnectOnError: () => true,
    });

    redisClient.on('connect', () => {
      console.log('Redis 连接成功');
    });

    redisClient.on('error', (err) => {
      // 降级：仅记录错误，不退出进程。
      console.error('Redis 错误:', err.message);
    });

    redisClient.on('close', () => {
      console.warn('Redis 连接关闭，等待自动重连...');
    });
  }

  return redisClient;
};

/**
 * 就绪探测：真实探测 Redis 是否可用。
 */
export const pingRedis = async (): Promise<boolean> => {
  try {
    const client = getRedisClient();
    const result = await client.ping();
    return result === 'PONG';
  } catch {
    return false;
  }
};

export const disconnectRedis = async (): Promise<void> => {
  if (redisClient) {
    try {
      await redisClient.quit();
    } catch {
      redisClient.disconnect();
    }
    redisClient = null;
    console.log('Redis 连接已关闭');
  }
};
