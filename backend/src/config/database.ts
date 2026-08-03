import mongoose from 'mongoose';
import { config } from './index';

const RETRY_INTERVAL_MS = 5000;

let stopped = false;
let retryTimer: NodeJS.Timeout | null = null;

export const connectDatabase = async (): Promise<void> => {
  try {
    await mongoose.connect(config.mongodbUri, {
      serverSelectionTimeoutMS: 5000,
    });
    console.log('MongoDB 连接成功');
  } catch (error) {
    if (stopped) return;
    console.error(`MongoDB 连接失败，服务降级运行，${RETRY_INTERVAL_MS / 1000} 秒后重试:`, error);
    retryTimer = setTimeout(() => {
      void connectDatabase();
    }, RETRY_INTERVAL_MS);
  }
};

export const disconnectDatabase = async (): Promise<void> => {
  stopped = true;
  if (retryTimer) {
    clearTimeout(retryTimer);
    retryTimer = null;
  }
  await mongoose.disconnect();
  console.log('MongoDB 连接已关闭');
};

export const pingDatabase = async (): Promise<boolean> => {
  if (mongoose.connection.readyState !== 1 || !mongoose.connection.db) {
    return false;
  }
  try {
    await mongoose.connection.db.admin().ping();
    return true;
  } catch {
    return false;
  }
};

mongoose.connection.on('disconnected', () => {
  console.warn('MongoDB 连接断开');
});

mongoose.connection.on('error', (err) => {
  console.error('MongoDB 错误:', err);
});
