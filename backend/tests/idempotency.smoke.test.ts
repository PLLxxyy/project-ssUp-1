/**
 * 初始化数据幂等性冒烟测试。
 *
 * 使用内存版 MongoDB（mongodb-memory-server），无需外部依赖，验证：
 * 1) 重复执行种子脚本不会重复创建账号 / 题目 / 考试；
 * 2) 重复执行不会清空已有的考试记录（ExamRecord）与错题本（WrongQuestion）。
 */
import assert from 'node:assert';
import { MongoMemoryServer } from 'mongodb-memory-server';

async function main() {
  const mongod = await MongoMemoryServer.create();
  process.env.MONGODB_URI = mongod.getUri('exam_system');
  process.env.NODE_ENV = process.env.NODE_ENV || 'test';

  // 在设置好 URI 后再导入，确保 config 读取到内存库地址。
  const { connectDatabase, disconnectDatabase } = await import('../src/config/database');
  const { runSeed } = await import('../src/seed');
  const { User } = await import('../src/models/User');
  const { Question } = await import('../src/models/Question');
  const { Exam } = await import('../src/models/Exam');
  const { ExamRecord } = await import('../src/models/ExamRecord');
  const { WrongQuestion } = await import('../src/models/WrongQuestion');

  try {
    await connectDatabase();

    // 第一次种子
    await runSeed();
    const users1 = await User.countDocuments();
    const questions1 = await Question.countDocuments();
    const exams1 = await Exam.countDocuments();
    console.log(`第一次种子后: 用户=${users1} 题目=${questions1} 考试=${exams1}`);

    // 模拟学生已有的考试记录与错题本（真实业务数据）。
    const student = await User.findOne({ role: 'student' });
    const exam = await Exam.findOne();
    const question = await Question.findOne();
    assert.ok(student && exam && question, '种子后应存在学生、考试、题目');

    const record = await ExamRecord.create({
      examId: exam!._id,
      studentId: student!._id,
      answers: [],
      totalScore: 100,
      obtainedScore: 80,
      status: 'graded',
    });
    const wrong = await WrongQuestion.create({
      studentId: student!._id,
      questionId: question!._id,
      userAnswer: 'X',
    });
    console.log('已写入 1 条考试记录与 1 条错题本记录');

    // 第二次种子（幂等）
    await runSeed();
    const users2 = await User.countDocuments();
    const questions2 = await Question.countDocuments();
    const exams2 = await Exam.countDocuments();
    console.log(`第二次种子后: 用户=${users2} 题目=${questions2} 考试=${exams2}`);

    // 断言：账号 / 题目 / 考试数量不变（未重复创建）。
    assert.strictEqual(users2, users1, '重复种子不应新增用户');
    assert.strictEqual(questions2, questions1, '重复种子不应新增题目');
    assert.strictEqual(exams2, exams1, '重复种子不应新增考试');
    console.log('✓ 重复执行未重复创建账号/题目/考试');

    // 断言：考试记录与错题本仍在（未被清空）。
    const recordStill = await ExamRecord.findById(record._id);
    const wrongStill = await WrongQuestion.findById(wrong._id);
    assert.ok(recordStill, '考试记录不应被清空');
    assert.ok(wrongStill, '错题本不应被清空');
    assert.strictEqual(await ExamRecord.countDocuments(), 1, '考试记录数应保持为 1');
    assert.strictEqual(await WrongQuestion.countDocuments(), 1, '错题本数应保持为 1');
    console.log('✓ 重复执行未清空考试记录与错题本');

    console.log('\n初始化数据幂等冒烟测试通过 ✅');
    await disconnectDatabase();
  } finally {
    await mongod.stop();
  }
}

main()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('初始化数据幂等冒烟测试失败 ❌:', err);
    process.exit(1);
  });
