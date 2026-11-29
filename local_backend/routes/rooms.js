const express = require('express');
const router = express.Router();
const { v4: uuidv4 } = require('uuid');
const { query, get, run, toTimestamp, parseJSON, stringifyJSON } = require('../database/db');
const { authenticateToken, requireAdmin } = require('../middleware/auth');
const { formatRoom, getSafeErrorMessage } = require('../utils/helpers');

// GET /api/rooms - List active rooms with optional building/capacity/amenity filters
router.get('/', authenticateToken, (req, res) => {
  try {
    const { building, minCapacity, amenity } = req.query;

    let sql = 'SELECT * FROM rooms WHERE is_active = 1';
    const params = [];

    if (building) {
      sql += ' AND building = ?';
      params.push(building);
    }

    if (minCapacity !== undefined) {
      const parsedMin = Number.parseInt(String(minCapacity), 10);
      if (!Number.isFinite(parsedMin) || parsedMin < 0) {
        return res.status(400).json({ error: 'minCapacity must be a non-negative integer' });
      }
      sql += ' AND capacity >= ?';
      params.push(parsedMin);
    }

    sql += ' ORDER BY building, name';

    let rooms = query(sql, params);
    if (amenity) {
      rooms = rooms.filter((room) => parseJSON(room.amenities, []).includes(amenity));
    }

    res.json(rooms.map(formatRoom));
  } catch (error) {
    console.error('Error listing rooms:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch rooms' });
  }
});

// GET /api/rooms/all - List all rooms including inactive (admin only)
router.get('/all', authenticateToken, requireAdmin, (req, res) => {
  try {
    const rooms = query('SELECT * FROM rooms ORDER BY building, name');
    res.json(rooms.map(formatRoom));
  } catch (error) {
    console.error('Error listing all rooms:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch rooms' });
  }
});

// GET /api/rooms/buildings - List distinct buildings for active rooms
router.get('/buildings', authenticateToken, (req, res) => {
  try {
    const buildings = query('SELECT DISTINCT building FROM rooms WHERE is_active = 1 ORDER BY building');
    res.json(buildings.map((b) => b.building));
  } catch (error) {
    console.error('Error listing buildings:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch buildings' });
  }
});

// GET /api/rooms/amenities - List distinct sorted amenities across active rooms
router.get('/amenities', authenticateToken, (req, res) => {
  try {
    const rooms = query('SELECT amenities FROM rooms WHERE is_active = 1');
    const amenitiesSet = new Set();

    rooms.forEach((room) => {
      parseJSON(room.amenities, []).forEach((a) => amenitiesSet.add(a));
    });

    res.json(Array.from(amenitiesSet).sort());
  } catch (error) {
    console.error('Error listing amenities:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch amenities' });
  }
});

// GET /api/rooms/:id - Fetch a single room by ID
router.get('/:id', authenticateToken, (req, res) => {
  try {
    const room = get('SELECT * FROM rooms WHERE id = ?', [req.params.id]);
    if (!room) {
      return res.status(404).json({ error: 'Room not found' });
    }

    res.json(formatRoom(room));
  } catch (error) {
    console.error('Error fetching room:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to fetch room' });
  }
});

// GET /api/rooms/:id/availability - Check scheduling conflicts within a time window
router.get('/:id/availability', authenticateToken, (req, res) => {
  try {
    const { startTime, endTime } = req.query;
    if (startTime === undefined || endTime === undefined) {
      return res.status(400).json({ error: 'startTime and endTime are required' });
    }

    const startTs = Number.parseInt(String(startTime), 10);
    const endTs = Number.parseInt(String(endTime), 10);
    if (!Number.isFinite(startTs) || !Number.isFinite(endTs) || endTs <= startTs) {
      return res.status(400).json({ error: 'Invalid time range: endTime must exceed startTime' });
    }

    const room = get('SELECT * FROM rooms WHERE id = ?', [req.params.id]);
    if (!room) {
      return res.status(404).json({ error: 'Room not found' });
    }

    const conflicts = query(
      `SELECT * FROM meetings
       WHERE room_id = ?
         AND status IN ('scheduled', 'ongoing')
         AND (
           (start_time < ? AND end_time > ?)
           OR (start_time >= ? AND start_time < ?)
           OR (end_time > ? AND end_time <= ?)
         )`,
      [req.params.id, endTs, startTs, startTs, endTs, startTs, endTs]
    );

    res.json({
      available: conflicts.length === 0,
      conflicts: conflicts.map((m) => ({
        id: m.id,
        title: m.title,
        startTime: m.start_time,
        endTime: m.end_time,
        organizerName: m.organizer_name,
      })),
    });
  } catch (error) {
    console.error('Error checking room availability:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to check room availability' });
  }
});

// POST /api/rooms - Create room (admin only)
router.post('/', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { name, building, floor, capacity, amenities, description, imageUrl } = req.body;
    const parsedCapacity = Number(capacity);

    if (!name || !building || !floor || !Number.isFinite(parsedCapacity) || parsedCapacity < 1) {
      return res.status(400).json({ error: 'Valid name, building, floor, and positive capacity are required' });
    }

    const roomId = uuidv4();
    const now = toTimestamp(new Date());

    run(
      `INSERT INTO rooms (
        id, name, building, floor, capacity, amenities,
        description, is_active, image_url, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        roomId,
        String(name).trim(),
        String(building).trim(),
        String(floor).trim(),
        Math.floor(parsedCapacity),
        stringifyJSON(amenities || []),
        description || null,
        1,
        imageUrl || null,
        now,
      ]
    );

    const room = get('SELECT * FROM rooms WHERE id = ?', [roomId]);
    const formatted = formatRoom(room);

    const io = req.app.get('io');
    if (io) {
      io.emit('room:created', formatted);
    }

    res.status(201).json(formatted);
  } catch (error) {
    console.error('Error creating room:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to create room' });
  }
});

// PUT /api/rooms/:id - Update room (admin only)
router.put('/:id', authenticateToken, requireAdmin, (req, res) => {
  try {
    const room = get('SELECT * FROM rooms WHERE id = ?', [req.params.id]);
    if (!room) {
      return res.status(404).json({ error: 'Room not found' });
    }

    const { name, building, floor, capacity, amenities, description, imageUrl } = req.body;
    const updates = [];
    const params = [];

    if (name !== undefined) { updates.push('name = ?'); params.push(String(name).trim()); }
    if (building !== undefined) { updates.push('building = ?'); params.push(String(building).trim()); }
    if (floor !== undefined) { updates.push('floor = ?'); params.push(String(floor).trim()); }
    if (capacity !== undefined) {
      const parsedCapacity = Number(capacity);
      if (!Number.isFinite(parsedCapacity) || parsedCapacity < 1) {
        return res.status(400).json({ error: 'capacity must be a positive number' });
      }
      updates.push('capacity = ?');
      params.push(Math.floor(parsedCapacity));
    }
    if (amenities !== undefined) { updates.push('amenities = ?'); params.push(stringifyJSON(amenities)); }
    if (description !== undefined) { updates.push('description = ?'); params.push(description); }
    if (imageUrl !== undefined) { updates.push('image_url = ?'); params.push(imageUrl); }

    if (updates.length === 0) {
      return res.status(400).json({ error: 'No fields to update' });
    }

    params.push(req.params.id);
    run(`UPDATE rooms SET ${updates.join(', ')} WHERE id = ?`, params);

    const updatedRoom = formatRoom(get('SELECT * FROM rooms WHERE id = ?', [req.params.id]));
    const io = req.app.get('io');
    if (io) {
      io.emit('room:updated', updatedRoom);
    }

    res.json(updatedRoom);
  } catch (error) {
    console.error('Error updating room:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update room' });
  }
});

// PATCH /api/rooms/:id/status - Activate or deactivate room (admin only)
router.patch('/:id/status', authenticateToken, requireAdmin, (req, res) => {
  try {
    const { isActive } = req.body;
    if (isActive === undefined) {
      return res.status(400).json({ error: 'isActive is required' });
    }

    const room = get('SELECT * FROM rooms WHERE id = ?', [req.params.id]);
    if (!room) {
      return res.status(404).json({ error: 'Room not found' });
    }

    run('UPDATE rooms SET is_active = ? WHERE id = ?', [isActive ? 1 : 0, req.params.id]);

    const updatedRoom = formatRoom(get('SELECT * FROM rooms WHERE id = ?', [req.params.id]));
    const io = req.app.get('io');
    if (io) {
      io.emit('room:updated', updatedRoom);
    }

    res.json(updatedRoom);
  } catch (error) {
    console.error('Error updating room status:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to update room status' });
  }
});

// DELETE /api/rooms/:id - Delete room if no meetings reference it (admin only)
router.delete('/:id', authenticateToken, requireAdmin, (req, res) => {
  try {
    const room = get('SELECT * FROM rooms WHERE id = ?', [req.params.id]);
    if (!room) {
      return res.status(404).json({ error: 'Room not found' });
    }

    const meetingCount = get('SELECT COUNT(*) as count FROM meetings WHERE room_id = ?', [req.params.id]);
    if ((meetingCount?.count || 0) > 0) {
      return res.status(409).json({
        error: 'Cannot delete room',
        message: 'This room has associated meetings. Please deactivate instead.',
      });
    }

    run('DELETE FROM rooms WHERE id = ?', [req.params.id]);

    const io = req.app.get('io');
    if (io) {
      io.emit('room:deleted', { id: req.params.id });
    }

    res.json({ message: 'Room deleted successfully' });
  } catch (error) {
    console.error('Error deleting room:', getSafeErrorMessage(error));
    res.status(500).json({ error: 'Failed to delete room' });
  }
});

module.exports = router;
