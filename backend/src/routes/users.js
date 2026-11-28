const router = require('express').Router();
const { User } = require('../models');
const { auth, requireRole } = require('../middleware/auth');
const { cache } = require('../config/redis');

// GET /api/users
router.get('/', auth, requireRole('admin', 'manager'), async (req, res) => {
  try {
    const cached = await cache.get('users:all');
    if (cached) return res.json({ data: cached, cached: true });

    const users = await User.findAll({
      attributes: { exclude: [] },
      order: [['createdAt', 'DESC']],
    });

    await cache.set('users:all', users, 300);
    res.json({ data: users });
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// GET /api/users/me
router.get('/me', auth, async (req, res) => {
  try {
    const user = await User.findByPk(req.user.id);
    if (!user) return res.status(404).json({ error: 'User not found' });
    res.json(user);
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// POST /api/users
router.post('/', auth, requireRole('admin'), async (req, res) => {
  try {
    const user = await User.create(req.body);
    await cache.del('users:all');
    res.status(201).json(user);
  } catch (err) {
    if (err.name === 'SequelizeUniqueConstraintError')
      return res.status(409).json({ error: 'Email already exists' });
    res.status(500).json({ error: 'Internal server error' });
  }
});

// PATCH /api/users/:id
router.patch('/:id', auth, requireRole('admin'), async (req, res) => {
  try {
    const user = await User.findByPk(req.params.id);
    if (!user) return res.status(404).json({ error: 'User not found' });
    await user.update(req.body);
    await cache.del('users:all');
    res.json(user);
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

module.exports = router;
