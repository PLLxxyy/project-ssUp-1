import dotenv from 'dotenv';
import { connectDatabase, disconnectDatabase } from './config/database';
import { User } from './models/User';
import { Question } from './models/Question';
import { Exam } from './models/Exam';
import { config } from './config';

dotenv.config();

const subjects = ['高等数学', '线性代数', '数据结构', '计算机网络'];
const knowledgePoints = {
  '高等数学': ['极限', '导数', '积分', '微分方程'],
  '线性代数': ['矩阵', '行列式', '特征值', '向量空间'],
  '数据结构': ['数组', '链表', '树', '图', '排序'],
  '计算机网络': ['OSI模型', 'TCP/IP', 'HTTP', '路由'],
};

const difficulties = ['easy', 'medium', 'hard'] as const;

const sampleQuestions = [
  {
    type: 'single' as const,
    content: '下列哪个不是JavaScript的基本数据类型？',
    options: [
      { key: 'A', content: 'String', isCorrect: false },
      { key: 'B', content: 'Number', isCorrect: false },
      { key: 'C', content: 'Array', isCorrect: true },
      { key: 'D', content: 'Boolean', isCorrect: false },
    ],
    answer: 'C',
    score: 2,
  },
  {
    type: 'single' as const,
    content: '在JavaScript中，typeof null 的返回值是什么？',
    options: [
      { key: 'A', content: 'null', isCorrect: false },
      { key: 'B', content: 'undefined', isCorrect: false },
      { key: 'C', content: 'object', isCorrect: true },
      { key: 'D', content: 'boolean', isCorrect: false },
    ],
    answer: 'C',
    score: 2,
  },
  {
    type: 'multiple' as const,
    content: '以下哪些是HTTP请求方法？',
    options: [
      { key: 'A', content: 'GET', isCorrect: true },
      { key: 'B', content: 'POST', isCorrect: true },
      { key: 'C', content: 'PUSH', isCorrect: false },
      { key: 'D', content: 'DELETE', isCorrect: true },
    ],
    answer: ['A', 'B', 'D'],
    score: 3,
  },
  {
    type: 'truefalse' as const,
    content: 'JavaScript是一种强类型语言。',
    answer: 'false',
    score: 2,
  },
  {
    type: 'truefalse' as const,
    content: 'HTML5引入了localStorage用于本地存储。',
    answer: 'true',
    score: 2,
  },
  {
    type: 'fill' as const,
    content: 'CSS中用于设置元素外边距的属性是______。',
    answer: 'margin',
    score: 2,
  },
  {
    type: 'fill' as const,
    content: 'JavaScript中声明常量使用的关键字是______。',
    answer: 'const',
    score: 2,
  },
  {
    type: 'essay' as const,
    content: '请简述React中虚拟DOM的工作原理及其优势。',
    answer: '虚拟DOM是React的核心概念...',
    score: 10,
  },
];

const typeLabel = (type: string): string =>
  type === 'single'
    ? '单选'
    : type === 'multiple'
    ? '多选'
    : type === 'truefalse'
    ? '判断'
    : type === 'fill'
    ? '填空'
    : '简答';

/**
 * 幂等地确保用户存在。
 * - 若邮箱已存在则不改动（不覆盖密码，避免破坏已有账号）；
 * - 若不存在则通过 create 创建（触发密码加密的 pre-save 钩子）。
 */
const ensureUser = async (data: {
  name: string;
  email: string;
  password: string;
  role: 'teacher' | 'student';
}) => {
  const existing = await User.findOne({ email: data.email });
  if (existing) {
    console.log('用户已存在，跳过创建:', existing.email);
    return existing;
  }
  const created = await User.create(data);
  console.log('创建用户:', created.email);
  return created;
};

/**
 * 执行幂等的种子逻辑（假定数据库连接已建立）。
 * 抽离为独立函数，便于被冒烟测试直接复用。
 */
export const runSeed = async () => {
  // 1) 账号：按邮箱幂等。
  const teacher = await ensureUser({
    name: '张老师',
    email: config.defaultTeacher.email,
    password: config.defaultTeacher.password,
    role: 'teacher',
  });

  const student = await ensureUser({
    name: '李同学',
    email: config.defaultStudent.email,
    password: config.defaultStudent.password,
    role: 'student',
  });

  // 2) 题目：以 (subject + content) 为稳定唯一键，确定性生成，缺失才插入。
  const questions = [];
  let questionIndex = 0;
  let createdCount = 0;

  for (const subject of subjects) {
    const points = knowledgePoints[subject as keyof typeof knowledgePoints];

    for (let i = 0; i < 5; i++) {
      const template = sampleQuestions[questionIndex % sampleQuestions.length];
      // 确定性地派生难度与知识点，保证重复执行结果一致。
      const difficulty = difficulties[questionIndex % difficulties.length];
      const knowledgePoint = points[i % points.length];
      const content = `【${subject}】${template.content}`;
      questionIndex++;

      const doc = {
        type: template.type,
        subject,
        knowledgePoints: [knowledgePoint],
        difficulty,
        score: template.score,
        content,
        options: template.options,
        answer: template.answer,
        explanation: `这是${typeLabel(template.type)}题的解析。`,
        createdBy: teacher._id,
      };

      // upsert：存在则不重复插入，不存在才写入。
      const result = await Question.findOneAndUpdate(
        { subject, content },
        { $setOnInsert: doc },
        { upsert: true, new: true, setDefaultsOnInsert: true }
      );
      if (result) {
        questions.push(result);
        // 判断是否为本次新建（createdAt 与 updatedAt 接近视为新建）。
      }
    }
  }

  createdCount = await Question.countDocuments({ subject: { $in: subjects } });
  console.log('题库题目总数:', createdCount);

  // 3) 考试：以标题为稳定唯一键，缺失才创建（不覆盖已有考试及其关联记录）。
  const examTitle = '前端技术综合测试';
  const existingExam = await Exam.findOne({ title: examTitle });

  if (existingExam) {
    console.log('考试已存在，跳过创建:', existingExam.title);
  } else {
    const examQuestions = questions.slice(0, 10);
    const now = new Date();
    const exam = await Exam.create({
      title: examTitle,
      description: '本测试包含HTML、CSS、JavaScript等前端核心知识点，时间为60分钟。',
      subject: '数据结构',
      totalScore: examQuestions.reduce((sum, q) => sum + q.score, 0),
      duration: 60,
      startTime: new Date(now.getTime() - 24 * 60 * 60 * 1000),
      endTime: new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000),
      status: 'published',
      shuffleQuestions: true,
      shuffleOptions: true,
      questions: examQuestions.map((q, index) => ({
        questionId: q._id,
        order: index + 1,
        score: q.score,
      })),
      createdBy: teacher._id,
    });
    console.log('创建考试:', exam.title);
  }

  // 注意：绝不对 ExamRecord / WrongQuestion 执行任何删除操作，保护学生答题与错题数据。

  console.log('数据库初始化完成（幂等）！');
  console.log('教师账号:', teacher.email, '密码:', config.defaultTeacher.password);
  console.log('学生账号:', student.email, '密码:', config.defaultStudent.password);

  return { teacher, student, questionCount: createdCount };
};

/**
 * 种子脚本入口：建立连接 -> 执行幂等种子 -> 关闭连接。
 * 重复执行不会重复创建账号/题目/考试，也绝不清空考试记录与错题本。
 */
const seed = async () => {
  console.log('开始初始化数据库（幂等模式）...');
  await connectDatabase();
  await runSeed();
  await disconnectDatabase();
  process.exit(0);
};

// 仅当作为脚本直接运行时才自动执行（被测试 import 时不执行）。
if (require.main === module) {
  seed().catch(async (error) => {
    console.error('初始化失败:', error);
    await disconnectDatabase().catch(() => undefined);
    process.exit(1);
  });
}
