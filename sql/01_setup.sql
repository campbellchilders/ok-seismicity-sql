-- ============================================================
-- 01_setup.sql
-- Create the project database.
-- Run once. Safe to rerun.
-- ============================================================

CREATE DATABASE IF NOT EXISTS ok_seismicity;
USE ok_seismicity;

-- MySQL only loads files from its secure import folder.
-- Check where that is before running 02_staging_tables.sql:
SHOW VARIABLES LIKE 'secure_file_priv';
