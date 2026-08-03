import mongoose from 'mongoose';
import { config } from './index';

export type HealthStatus = {
  status: 'up' | 'down';
  latencyMs?: number;
  error?: string;
};

export const connectDatabase = async (): Promise<void> => {
  try {
    await mongoose.connect(config.mongodbUri, {
      serverSelectionTimeoutMS: 5000,
      connectTimeoutMS: 10000,
    });
    console.log('MongoDB 连接成功');
  } catch (error) {
    console.error('MongoDB 连接失败，服务将降级运行并持续重试:', error);
  }
};

mongoose.connection.on('disconnected', () => {
  console.warn('MongoDB 连接断开，尝试重新连接...');
});

mongoose.connection.on('error', (err) => {
  console.error('MongoDB 错误:', err);
});

export const checkMongoHealth = async (): Promise<HealthStatus> => {
  if (mongoose.connection.readyState !== 1) {
    return {
      status: 'down',
      error: `connection readyState=${mongoose.connection.readyState}`,
    };
  }

  const start = Date.now();
  try {
    const db = mongoose.connection.db;
    if (!db) {
      return { status: 'down', error: 'database handle not available' };
    }
    await db.admin().ping();
    return { status: 'up', latencyMs: Date.now() - start };
  } catch (error) {
    return {
      status: 'down',
      error: error instanceof Error ? error.message : String(error),
    };
  }
};

export const disconnectDatabase = async (): Promise<void> => {
  if (mongoose.connection.readyState !== 0) {
    await mongoose.disconnect();
    console.log('MongoDB 连接已关闭');
  }
};
