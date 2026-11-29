// ============================================================================
// ICS PARSER UTILITY
// ============================================================================
// Parses iCalendar (.ics) files from Exchange/Outlook emails
// Extracts meeting details including VALARM reminder preferences

const ICAL = require('ical.js');

const WINDOWS_TZ_OFFSETS_MINUTES = {
  'india standard time': 330,
  'sri lanka standard time': 330,
  'nepal standard time': 345,
  'myanmar standard time': 390,
  'bangladesh standard time': 360,
  'pakistan standard time': 300,
  'arabian standard time': 240,
  'singapore standard time': 480,
  'china standard time': 480,
  'taipei standard time': 480,
  'se asia standard time': 420,
  'tokyo standard time': 540,
  'korea standard time': 540,
  'w. australia standard time': 480,
  'aus central w. standard time': 525,
  'australia central standard time': 570,
  'australia eastern standard time': 600,
  'pacific standard time': -480,
  'mountain standard time': -420,
  'central standard time': -360,
  'eastern standard time': -300,
  'greenwich standard time': 0,
  'gmt standard time': 0,
  utc: 0,
};

function normalizeTzid(tzid) {
  return String(tzid || '').trim().toLowerCase();
}

function getOffsetForWindowsTzid(tzid) {
  return WINDOWS_TZ_OFFSETS_MINUTES[normalizeTzid(tzid)];
}

function getOffsetFromGmtLabel(tzid) {
  const value = String(tzid || '').trim();
  // Examples: (GMT-08.00) Pacific Time..., (GMT+05.30) Chennai Kolkata Mumbai New Delhi
  const match = value.match(/\(GMT\s*([+-])\s*(\d{1,2})(?:\.(\d{2}))?\)/i);
  if (!match) return null;

  const sign = match[1] === '-' ? -1 : 1;
  const hours = Number(match[2]);
  const minutes = Number(match[3] || '0');

  if (!Number.isFinite(hours) || !Number.isFinite(minutes)) return null;
  return sign * (hours * 60 + minutes);
}

function getDefaultConfiguredOffsetMinutes() {
  const { defaultUtcOffsetMinutes } = require('../config/env').getConfig().exchange;
  return Number.isFinite(defaultUtcOffsetMinutes) ? defaultUtcOffsetMinutes : null;
}

function getForcedConfiguredOffsetMinutes() {
  const { forceUtcOffsetMinutes } = require('../config/env').getConfig().exchange;
  return Number.isFinite(forceUtcOffsetMinutes) ? forceUtcOffsetMinutes : null;
}

function wallTimeToUnixWithOffset(icalTime, offsetMinutes) {
  if (!icalTime || !Number.isFinite(offsetMinutes)) return null;

  const year = Number(icalTime.year);
  const month = Number(icalTime.month);
  const day = Number(icalTime.day);
  const hour = Number(icalTime.hour || 0);
  const minute = Number(icalTime.minute || 0);
  const second = Number(icalTime.second || 0);

  if (!year || !month || !day) return null;

  const utcMs = Date.UTC(year, month - 1, day, hour, minute, second);
  return Math.floor((utcMs - offsetMinutes * 60 * 1000) / 1000);
}

function toUnixTimestampFromIcalTime(icalTime, tzid = null) {
  if (!icalTime) return null;

  // Use explicit GMT offset embedded in Outlook TZID labels when present.
  const gmtLabelOffsetMinutes = getOffsetFromGmtLabel(tzid);
  if (Number.isFinite(gmtLabelOffsetMinutes)) {
    const offsetTs = wallTimeToUnixWithOffset(icalTime, gmtLabelOffsetMinutes);
    if (offsetTs !== null) {
      return offsetTs;
    }
  }

  // Hard override for environments where Outlook/Exchange emits unreliable TZID values.
  const forcedOffsetMinutes = getForcedConfiguredOffsetMinutes();
  if (Number.isFinite(forcedOffsetMinutes)) {
    const forcedTs = wallTimeToUnixWithOffset(icalTime, forcedOffsetMinutes);
    if (forcedTs !== null) {
      return forcedTs;
    }
  }

  const mappedOffsetMinutes = getOffsetForWindowsTzid(tzid);
  if (Number.isFinite(mappedOffsetMinutes)) {
    const mappedTs = wallTimeToUnixWithOffset(icalTime, mappedOffsetMinutes);
    if (mappedTs !== null) {
      return mappedTs;
    }
  }

  const configuredOffsetMinutes = getDefaultConfiguredOffsetMinutes();
  if (Number.isFinite(configuredOffsetMinutes)) {
    const configuredTs = wallTimeToUnixWithOffset(icalTime, configuredOffsetMinutes);
    if (configuredTs !== null) {
      return configuredTs;
    }
  }

  try {
    // Prefer ICAL's own epoch conversion to preserve TZID semantics.
    if (typeof icalTime.toUnixTime === 'function') {
      return icalTime.toUnixTime();
    }
  } catch (_) {
    // fall through to JS Date conversion
  }

  const jsDate = typeof icalTime.toJSDate === 'function'
    ? icalTime.toJSDate()
    : new Date(icalTime);

  if (Number.isNaN(jsDate.getTime())) {
    return null;
  }

  return Math.floor(jsDate.getTime() / 1000);
}

/**
 * Parse .ics file content
 * @param {String} icsData - Raw .ics file content
 * @returns {Object} Parsed meeting details
 */
function parseICS(icsData) {
  try {
    // Parse iCalendar data
    const jcalData = ICAL.parse(icsData);
    const comp = new ICAL.Component(jcalData);
    const vevent = comp.getFirstSubcomponent('vevent');
    
    if (!vevent) {
      throw new Error('No VEVENT component found in .ics file');
    }

    // Extract basic properties
    const uid = vevent.getFirstPropertyValue('uid');
    const method = comp.getFirstPropertyValue('method') || 'REQUEST';
    const prodId = comp.getFirstPropertyValue('prodid') || '';
    const calendarSource = comp.getFirstPropertyValue('x-meeting-scheduler-source') || '';
    const summary = vevent.getFirstPropertyValue('summary') || 'Untitled Meeting';
    const description = vevent.getFirstPropertyValue('description') || '';
    const location = vevent.getFirstPropertyValue('location') || '';
    const eventOrigin = vevent.getFirstPropertyValue('x-meeting-scheduler-origin') || '';
    const sequence = vevent.getFirstPropertyValue('sequence') || 0;
    const status = (vevent.getFirstPropertyValue('status') || '').toUpperCase();
    
    // Extract timestamps
    const dtstartProp = vevent.getFirstProperty('dtstart');
    const dtendProp = vevent.getFirstProperty('dtend');
    const dtstart = dtstartProp ? dtstartProp.getFirstValue() : null;
    const dtend = dtendProp ? dtendProp.getFirstValue() : null;
    const lastModified = vevent.getFirstPropertyValue('last-modified') || vevent.getFirstPropertyValue('dtstamp');
    const startTzid = dtstartProp ? dtstartProp.getParameter('tzid') : null;
    const endTzid = dtendProp ? dtendProp.getParameter('tzid') : null;
    const startTimestamp = toUnixTimestampFromIcalTime(dtstart, startTzid);
    const endTimestamp = toUnixTimestampFromIcalTime(dtend, endTzid);
    const lastModifiedTimestamp = toUnixTimestampFromIcalTime(lastModified);
    
    // Extract organizer
    const organizerProp = vevent.getFirstProperty('organizer');
    const organizer = {
      email: extractEmailFromProperty(organizerProp),
      name: organizerProp ? organizerProp.getParameter('cn') : ''
    };
    
    // Extract attendees
    const attendeeProps = vevent.getAllProperties('attendee');
    const attendees = attendeeProps.map(prop => ({
      email: extractEmailFromProperty(prop),
      name: prop.getParameter('cn') || '',
      role: prop.getParameter('role') || 'REQ-PARTICIPANT',
      partstat: prop.getParameter('partstat') || 'NEEDS-ACTION'
    }));
    
    // Extract VALARM (reminder) if exists
    const valarm = vevent.getFirstSubcomponent('valarm');
    let reminderMinutes = null;
    
    if (valarm) {
      const trigger = valarm.getFirstPropertyValue('trigger');
      if (trigger) {
        reminderMinutes = parseVALARM(trigger);
      }
    }
    
    return {
      uid,
      method: method.toUpperCase(),
      prodId,
      calendarSource,
      eventOrigin,
      summary,
      description,
      location,
      status,
      sequence: parseInt(sequence),
      startTzid: startTzid || null,
      endTzid: endTzid || null,
      startTimestamp,
      endTimestamp,
      lastModifiedTimestamp,
      dtstart: dtstart ? dtstart.toJSDate() : null,
      dtend: dtend ? dtend.toJSDate() : null,
      lastModified: lastModified ? (lastModified.toJSDate ? lastModified.toJSDate() : new Date(lastModified)) : new Date(),
      organizer,
      attendees,
      reminderMinutes
    };
  } catch (error) {
    console.error('Error parsing .ics file:', error);
    throw new Error(`Failed to parse .ics file: ${error.message}`);
  }
}

/**
 * Extract email address from ORGANIZER or ATTENDEE property
 * @param {Object} property - ICAL property object
 * @returns {String} Email address
 */
function extractEmailFromProperty(property) {
  if (!property) return '';
  
  const value = property.getFirstValue();
  if (!value) return '';
  
  // Handle mailto: prefix
  if (typeof value === 'string') {
    return value.replace(/^mailto:/i, '').trim();
  }
  
  return String(value).replace(/^mailto:/i, '').trim();
}

/**
 * Parse VALARM TRIGGER to extract reminder minutes
 * Handles formats like: -PT15M, -PT30M, -PT1H, etc.
 * @param {Object|String} trigger - ICAL trigger value or duration
 * @returns {Number} Minutes before meeting, or null if invalid
 */
function parseVALARM(trigger) {
  try {
    let duration;
    
    // Handle ICAL.Duration object
    if (trigger && typeof trigger.toSeconds === 'function') {
      duration = trigger;
    }
    // Handle string duration like "-PT15M"
    else if (typeof trigger === 'string') {
      // Remove leading minus sign for parsing
      const durationStr = trigger.replace(/^-/, '');
      duration = ICAL.Duration.fromString(durationStr);
    }
    else {
      return null;
    }
    
    // Convert to minutes (take absolute value since it's negative in .ics)
    const seconds = Math.abs(duration.toSeconds());
    const minutes = Math.round(seconds / 60);
    
    return minutes > 0 ? minutes : null;
  } catch (error) {
    console.error('Error parsing VALARM trigger:', error);
    return null;
  }
}

/**
 * Extract attendee email addresses from parsed .ics data
 * @param {Array} attendees - Array of attendee objects from parseICS
 * @returns {Array} Array of email addresses
 */
function extractAttendeeEmails(attendees) {
  if (!Array.isArray(attendees)) return [];
  
  return attendees
    .map(attendee => attendee.email)
    .filter(email => email && email.length > 0);
}

/**
 * Check if .ics content is a meeting cancellation
 * @param {String} icsData - Raw .ics content
 * @returns {Boolean} True if it's a cancellation
 */
function isCancellation(icsData) {
  try {
    const jcalData = ICAL.parse(icsData);
    const comp = new ICAL.Component(jcalData);
    const method = comp.getFirstPropertyValue('method');
    
    return method && method.toUpperCase() === 'CANCEL';
  } catch (error) {
    return false;
  }
}

/**
 * Check if .ics content is valid
 * @param {String} icsData - Raw .ics content
 * @returns {Boolean} True if valid .ics file
 */
function isValidICS(icsData) {
  if (!icsData || typeof icsData !== 'string') return false;
  
  try {
    const jcalData = ICAL.parse(icsData);
    const comp = new ICAL.Component(jcalData);
    const vevent = comp.getFirstSubcomponent('vevent');
    
    return !!vevent;
  } catch (error) {
    return false;
  }
}

module.exports = {
  parseICS,
  parseVALARM,
  extractAttendeeEmails,
  isCancellation,
  isValidICS
};
