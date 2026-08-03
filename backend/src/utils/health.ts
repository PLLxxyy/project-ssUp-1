import mongoose from 'mongoose';
import { getRedisClient } from '../config/redis';

export interface DependencyStatus {
  status: 'up' | 'down';
  latencyMs?: number;
  error?: string;
}

export interface HealthStatus {
  status: 'ok' | 'degraded' | 'down';
  timestamp: string;
  environment: string;
  uptime: number;
  dependencies: {
    mongodb: DependencyStatus;
    redis: DependencyStatus;
  };
}

const pingWithTimeout = async (
  ping: () => Promise<unknown>,
  timeoutMs = 3000
): Promise<{ ok: true; latencyMs: number } | { ok: false; error: string }> => {
  const start = Date.now();
  try {
    await Promise.race([
      ping(),
      new Promise<never>((_, reject) =>
        setTimeout(() => reject(new Error('ping timeout')), timeoutMs)
      ),
    ]);
    return { ok: true, latencyMs: Date.now() - start };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : String(err),
    };
  }
};

export const checkMongoDB = async (): Promise<DependencyStatus> => {
  const result = await pingWithTimeout(async () => {
    if (mongoose.connection.readyState !== 1 || !mongoose.connection.db) {
      throw new Error(`connection state: ${mongoose.connection.readyState}`);
    }
    await mongoose.connection.db.admin().ping();
  });
  if (result.ok) {
    return { status: 'up', latencyMs: result.latencyMs };
  }
  return { status: 'down', error: result.error };
};

export const checkRedis = async (): Promise<DependencyStatus> => {
  const result = await pingWithTimeout(async () => {
    const client = getRedisClient();
    if (client.status !== 'ready') {
      throw new Error(`connection state: ${client.status}`);
    }
    const pong = await client.ping();
    if (pong !== 'PONG') {
      throw new Error(`unexpected response: ${pong}`);
    }
  });
  if (result.ok) {
    return { status: 'up', latencyMs: result.latencyMs };
  }
  return { status: 'down', error: result.error };
};

export const getHealthStatus = async (
  environment: string
): Promise<HealthStatus> => {
  const [mongodb, redis] = await Promise.all([
    checkMongoDB(),
    checkRedis(),
  ]);

  const allUp = mongodb.status === 'up' && redis.status === 'up';
  const anyUp = mongodb.status === 'up' || redis.status === 'up';

  const overall = allUp ? 'ok' : anyUp ? 'degraded' : 'down';

  return {
    status: overall,
    timestamp: new Date().toISOString(),
    environment,
    uptime: process.uptime(),
    dependencies: { mongodb, redis },
  };
};
