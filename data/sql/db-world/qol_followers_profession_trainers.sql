-- mod-QOL-followers: complete profession trainers + recipe vendors for Medivh (Trainer Book follower).
--
-- Entries 601300-601313: one trainer per profession. The trainer list is the union of every
-- tradeskill trainer (trainer.Type = 2) teaching that skill, so all ranks (Apprentice -> Grand Master)
-- and every recipe a city/Outland/Northrend trainer teaches are available from one NPC.
-- Specialization recipes keep their ReqAbility requirement.
-- The same entries are also vendors: every recipe item (item class 9) sold by any vendor for that skill.
-- The client shows at most 150 items per vendor, so the list is split into pages:
--   page 1 = 601300 + idx, page 2 = 601320 + idx, page 3 = 601340 + idx.
-- Vendor conditions (CONDITION_SOURCE_TYPE_NPC_VENDOR) for the recipes are copied to the new entries.
--
-- Generated from the live world tables, idempotent (deletes and rebuilds its own id range).

-- ---------------------------------------------------------------------------
-- Cleanup of own id range
-- ---------------------------------------------------------------------------
DELETE FROM `conditions` WHERE `SourceTypeOrReferenceId` = 23 AND `SourceGroup` BETWEEN 601300 AND 601359;
DELETE FROM `npc_vendor` WHERE `entry` BETWEEN 601300 AND 601359;
DELETE FROM `creature_default_trainer` WHERE `CreatureId` BETWEEN 601300 AND 601359;
DELETE FROM `trainer_spell` WHERE `TrainerId` BETWEEN 601300 AND 601359;
DELETE FROM `trainer` WHERE `Id` BETWEEN 601300 AND 601359;
DELETE FROM `creature_template_model` WHERE `CreatureID` BETWEEN 601300 AND 601359;
DELETE FROM `creature_template` WHERE `entry` BETWEEN 601300 AND 601359;

-- ---------------------------------------------------------------------------
-- Professions (idx must match the code in UtilityFollowerCommon.h)
-- ---------------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS `qol_prof`;
CREATE TEMPORARY TABLE `qol_prof` (
    `idx`   TINYINT UNSIGNED NOT NULL PRIMARY KEY,
    `skill` SMALLINT UNSIGNED NOT NULL,
    `pname` VARCHAR(32) NOT NULL
);
INSERT INTO `qol_prof` (`idx`, `skill`, `pname`) VALUES
(0, 171, 'Alchemy'),
(1, 164, 'Blacksmithing'),
(2, 333, 'Enchanting'),
(3, 202, 'Engineering'),
(4, 182, 'Herbalism'),
(5, 773, 'Inscription'),
(6, 755, 'Jewelcrafting'),
(7, 165, 'Leatherworking'),
(8, 186, 'Mining'),
(9, 393, 'Skinning'),
(10, 197, 'Tailoring'),
(11, 185, 'Cooking'),
(12, 129, 'First Aid'),
(13, 356, 'Fishing');

-- ---------------------------------------------------------------------------
-- Trainer spells: union of all tradeskill trainers per skill
-- ---------------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS `qol_trainer_skill`;
CREATE TEMPORARY TABLE `qol_trainer_skill` AS
SELECT ts.`TrainerId`, MAX(ts.`ReqSkillLine`) AS `skill`
FROM `trainer_spell` ts
JOIN `trainer` t ON t.`Id` = ts.`TrainerId`
WHERE t.`Type` = 2 AND ts.`TrainerId` < 601300
GROUP BY ts.`TrainerId`;

DROP TEMPORARY TABLE IF EXISTS `qol_ts`;
CREATE TEMPORARY TABLE `qol_ts` AS
SELECT 601300 + p.`idx` AS `TrainerId`, ts.`SpellId`,
       MIN(ts.`MoneyCost`) AS `MoneyCost`, MAX(ts.`ReqSkillLine`) AS `ReqSkillLine`, MIN(ts.`ReqSkillRank`) AS `ReqSkillRank`,
       MIN(ts.`ReqAbility1`) AS `ReqAbility1`, MIN(ts.`ReqAbility2`) AS `ReqAbility2`, MIN(ts.`ReqAbility3`) AS `ReqAbility3`,
       MIN(ts.`ReqLevel`) AS `ReqLevel`
FROM `trainer_spell` ts
JOIN `qol_trainer_skill` m ON m.`TrainerId` = ts.`TrainerId`
JOIN `qol_prof` p ON p.`skill` = m.`skill`
GROUP BY p.`idx`, ts.`SpellId`;

-- ---------------------------------------------------------------------------
-- Vendor recipes: every recipe item sold by any vendor, per skill, paged by 150
-- ---------------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS `qol_recipe`;
CREATE TEMPORARY TABLE `qol_recipe` AS
SELECT p.`idx`, v.`item`,
       IF(MIN(v.`ExtendedCost`) = 0, 0, MIN(v.`ExtendedCost`)) AS `ExtendedCost`,
       MIN(i.`RequiredSkillRank`) AS `rnk`, MIN(i.`name`) AS `iname`
FROM `npc_vendor` v
JOIN `item_template` i ON i.`entry` = v.`item`
JOIN `qol_prof` p ON p.`skill` = i.`RequiredSkill`
WHERE i.`class` = 9 AND v.`item` > 0 AND v.`entry` NOT BETWEEN 601300 AND 601359
GROUP BY p.`idx`, v.`item`;

DROP TEMPORARY TABLE IF EXISTS `qol_vendor`;
CREATE TEMPORARY TABLE `qol_vendor` AS
SELECT r.`idx`, r.`item`, r.`ExtendedCost`,
       ROW_NUMBER() OVER (PARTITION BY r.`idx` ORDER BY r.`rnk`, r.`iname`, r.`item`) - 1 AS `rn`
FROM `qol_recipe` r;

-- ---------------------------------------------------------------------------
-- Creature templates (cloned from a stock Dalaran trainer; the module sets display, faction and flags)
-- npcflag 209 = GOSSIP | TRAINER | TRAINER_PROFESSION | VENDOR (TRAINER_CLASS would make the client reject the window)
-- ---------------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS `qol_targets`;
CREATE TEMPORARY TABLE `qol_targets` AS
SELECT 601300 + p.`idx` AS `entry`, CAST(CONCAT(p.`pname`, ' Trainer') AS CHAR(64)) AS `subname`, 209 AS `npcflag`
FROM `qol_prof` p;
INSERT INTO `qol_targets` (`entry`, `subname`, `npcflag`)
SELECT DISTINCT 601300 + 20 * (v.`rn` DIV 150) + v.`idx`, CONCAT(p.`pname`, ' Recipes'), 129
FROM `qol_vendor` v JOIN `qol_prof` p ON p.`idx` = v.`idx`
WHERE v.`rn` >= 150;

DROP TEMPORARY TABLE IF EXISTS `qol_ct`;
CREATE TEMPORARY TABLE `qol_ct` LIKE `creature_template`;
ALTER TABLE `qol_ct` DROP PRIMARY KEY, ADD COLUMN `qol_target` INT UNSIGNED NOT NULL;
INSERT INTO `qol_ct` SELECT c.*, t.`entry` FROM `creature_template` c JOIN `qol_targets` t WHERE c.`entry` = 26914;
UPDATE `qol_ct` q JOIN `qol_targets` t ON t.`entry` = q.`qol_target`
SET q.`entry` = t.`entry`, q.`name` = 'Medivh', q.`subname` = t.`subname`, q.`npcflag` = t.`npcflag`,
    q.`gossip_menu_id` = 0, q.`faction` = 35, q.`AIName` = '', q.`ScriptName` = '';
ALTER TABLE `qol_ct` DROP COLUMN `qol_target`;
INSERT INTO `creature_template` SELECT * FROM `qol_ct`;

INSERT INTO `creature_template_model` (`CreatureID`, `Idx`, `CreatureDisplayID`, `DisplayScale`, `Probability`, `VerifiedBuild`)
SELECT `entry`, 0, 18718, 1, 1, 0 FROM `qol_targets`;

-- ---------------------------------------------------------------------------
-- Trainers
-- ---------------------------------------------------------------------------
INSERT INTO `trainer` (`Id`, `Type`, `Requirement`, `Greeting`, `VerifiedBuild`)
SELECT 601300 + `idx`, 2, 0, NULL, 0 FROM `qol_prof`;

INSERT INTO `trainer_spell` (`TrainerId`, `SpellId`, `MoneyCost`, `ReqSkillLine`, `ReqSkillRank`, `ReqAbility1`, `ReqAbility2`, `ReqAbility3`, `ReqLevel`, `VerifiedBuild`)
SELECT `TrainerId`, `SpellId`, `MoneyCost`, `ReqSkillLine`, `ReqSkillRank`, `ReqAbility1`, `ReqAbility2`, `ReqAbility3`, `ReqLevel`, 0 FROM `qol_ts`;

INSERT INTO `creature_default_trainer` (`CreatureId`, `TrainerId`)
SELECT 601300 + `idx`, 601300 + `idx` FROM `qol_prof`;

-- ---------------------------------------------------------------------------
-- Vendors
-- ---------------------------------------------------------------------------
INSERT INTO `npc_vendor` (`entry`, `slot`, `item`, `maxcount`, `incrtime`, `ExtendedCost`, `VerifiedBuild`)
SELECT 601300 + 20 * (`rn` DIV 150) + `idx`, `rn` MOD 150, `item`, 0, 0, `ExtendedCost`, 0 FROM `qol_vendor`;

DROP TEMPORARY TABLE IF EXISTS `qol_cond`;
CREATE TEMPORARY TABLE `qol_cond` AS
SELECT DISTINCT 601300 + 20 * (v.`rn` DIV 150) + v.`idx` AS `SourceGroup`, c.`SourceEntry`, c.`SourceId`, c.`ElseGroup`,
       c.`ConditionTypeOrReference`, c.`ConditionTarget`, c.`ConditionValue1`, c.`ConditionValue2`, c.`ConditionValue3`,
       c.`NegativeCondition`, c.`ErrorType`, c.`ErrorTextId`, c.`ScriptName`, c.`Comment`
FROM `conditions` c
JOIN `qol_vendor` v ON v.`item` = c.`SourceEntry`
WHERE c.`SourceTypeOrReferenceId` = 23 AND c.`SourceGroup` NOT BETWEEN 601300 AND 601359;

INSERT IGNORE INTO `conditions` (`SourceTypeOrReferenceId`, `SourceGroup`, `SourceEntry`, `SourceId`, `ElseGroup`,
    `ConditionTypeOrReference`, `ConditionTarget`, `ConditionValue1`, `ConditionValue2`, `ConditionValue3`,
    `NegativeCondition`, `ErrorType`, `ErrorTextId`, `ScriptName`, `Comment`)
SELECT 23, `SourceGroup`, `SourceEntry`, `SourceId`, `ElseGroup`, `ConditionTypeOrReference`, `ConditionTarget`,
       `ConditionValue1`, `ConditionValue2`, `ConditionValue3`, `NegativeCondition`, `ErrorType`, `ErrorTextId`,
       `ScriptName`, `Comment`
FROM `qol_cond`;

DROP TEMPORARY TABLE IF EXISTS `qol_cond`, `qol_ct`, `qol_targets`, `qol_vendor`, `qol_recipe`, `qol_ts`, `qol_trainer_skill`, `qol_prof`;
