import mongoose from 'mongoose';
import { config } from './index';

let hasConnectedOnce = false;

/**
 * 连接 MongoDB。
 *
 * 生产级要求：依赖不可用时进行降级，进程不退出。因此这里在首次连接失败时
 * 不再调用 process.exit，而是记录错误并交由 Mongoose 的重连机制在后台持续重试，
 * 应用继续以“未就绪”状态运行（就绪探针会反映真实依赖状态）。
 */
export const connectDatabase = async (): Promise<void> => {
  mongoose.connection.on('connected', () => {
    hasConnectedOnce = true;
    console.log('MongoDB 连接成功');
  });

  mongoose.connection.on('disconnected', () => {
    console.warn('MongoDB 连接断开，等待自动重连...');
  });

  mongoose.connection.on('error', (err) => {
    console.error('MongoDB 错误:', err.message);
  });

  try {
    await mongoose.connect(config.mongodbUri, {
      serverSelectionTimeoutMS: 5000,
    });
  } catch (error) {
    // 降级：不退出进程，Mongoose 会在后台按需重连。
    console.error(
      'MongoDB 首次连接失败，进入降级模式（进程继续运行，将在后台重试）:',
      (error as Error).message
    );
  }
};

/**
 * 就绪探测：真实探测 MongoDB 是否可用。
 * 使用 admin ping 命令验证连接确实可用，而非仅依赖 readyState。
 */
export const pingDatabase = async (): Promise<boolean> => {
  try {
    if (mongoose.connection.readyState !== 1 || !mongoose.connection.db) {
      return false;
    }
    await mongoose.connection.db.admin().ping();
    return true;
  } catch {
    return false;
  }
};

export const isDatabaseConnected = (): boolean => mongoose.connection.readyState === 1;

export const wasDatabaseEverConnected = (): boolean => hasConnectedOnce;

export const disconnectDatabase = async (): Promise<void> => {
  if (mongoose.connection.readyState !== 0) {
    await mongoose.connection.close();
    console.log('MongoDB 连接已关闭');
  }
};
