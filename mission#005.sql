-- =============================================================
-- Beruch Consulting — Mission #005 : CaféCo
-- Volet 1 : Fiabilisation des données de caisse
-- SGBD : PostgreSQL
--
-- Pipeline en 4 tables :
--   1. dirty_cafe_sales        -> données brutes importées (tout en texte)
--   2. dirty_cafe_sales_clean  -> erreurs neutralisées en NULL, types convertis
--   3. prix_ref                -> grille tarifaire dérivée des données
--   4. cafe_final              -> valeurs manquantes reconstruites par règles métier
-- =============================================================


-- -------------------------------------------------------------
-- 1 TABLE BRUTE (STAGING)
-- Toutes les colonnes sont en TEXT : une table typée échouerait
-- à l'import sur la première valeur 'ERROR' ou 'UNKNOWN'.
-- -------------------------------------------------------------
DROP TABLE IF EXISTS dirty_cafe_sales;
CREATE TABLE dirty_cafe_sales (
    "Transaction ID"    TEXT,
    "Item"              TEXT,
    "Quantity"          TEXT,
    "Price Per Unit"    TEXT,
    "Total Spent"       TEXT,
    "Payment Method"    TEXT,
    "Location"          TEXT,
    "Transaction Date"  TEXT
);
-- Import du CSV : via pgAdmin (clic droit sur la table > Import/Export Data,
-- en cochant l'option d'en-tête), ou en ligne de commande psql :
\copy dirty_cafe_sales FROM 'chemin/vers/dirty_cafe_sales.csv' WITH (FORMAT csv, HEADER true);

-- Contrôl
SELECT COUNT(*) FROM dirty_cafe_sales;


-- -------------------------------------------------------------
-- 2. TABLE NETTOYÉE
-- Principe : NETTOYER puis CONVERTIR.
-- On transforme d'abord les trois formes d'erreur ('', 'ERROR',
-- 'UNKNOWN') en NULL, AVANT tout cast. Un NULL se convertit sans
-- erreur vers n'importe quel type, ce qui évite les échecs.
-- -------------------------------------------------------------
DROP TABLE IF EXISTS dirty_cafe_sales_clean;
CREATE TABLE dirty_cafe_sales_clean AS
WITH cleaned AS (
    SELECT
        NULLIF(NULLIF(NULLIF(trim("Transaction ID"),   ''), 'ERROR'), 'UNKNOWN') AS transaction_id,
        NULLIF(NULLIF(NULLIF(trim("Item"),             ''), 'ERROR'), 'UNKNOWN') AS item,
        NULLIF(NULLIF(NULLIF(trim("Quantity"),         ''), 'ERROR'), 'UNKNOWN') AS quantity,
        NULLIF(NULLIF(NULLIF(trim("Price Per Unit"),   ''), 'ERROR'), 'UNKNOWN') AS price_per_unit,
        NULLIF(NULLIF(NULLIF(trim("Total Spent"),      ''), 'ERROR'), 'UNKNOWN') AS total_spent,
        NULLIF(NULLIF(NULLIF(trim("Payment Method"),   ''), 'ERROR'), 'UNKNOWN') AS payment_method,
        NULLIF(NULLIF(NULLIF(trim("Location"),         ''), 'ERROR'), 'UNKNOWN') AS location,
        NULLIF(NULLIF(NULLIF(trim("Transaction Date"), ''), 'ERROR'), 'UNKNOWN') AS transaction_date
    FROM public.dirty_cafe_sales
)
SELECT
    transaction_id,
    item,
    quantity::int                  AS quantity,
    price_per_unit::numeric(10,2)  AS price_per_unit,
    total_spent::numeric(10,2)     AS total_spent,
    payment_method,
    location,
    transaction_date::date         AS transaction_date
FROM cleaned;

-- -------------------------------------------------------------
-- 3 TABLE DE RÉFÉRENCE TARIFAIRE
-- Deux propriétés du jeu de données ont été vérifiées au préalable :
--   - chaque produit a un prix unitaire unique et constant ;
--   - la relation total = quantité x prix est vraie sur 100 %
--     des lignes complètes.
-- La grille tarifaire est donc extraite des données elles-mêmes.
-- MAX() sert simplement à retourner ce prix unique par produit.
-- -------------------------------------------------------------
DROP TABLE IF EXISTS prix_ref;
CREATE TABLE prix_ref AS
SELECT
    item,
    MAX(price_per_unit) AS prix
FROM dirty_cafe_sales_clean
WHERE item IS NOT NULL
  AND price_per_unit IS NOT NULL
GROUP BY item;

-- Contrôle : 8 produits, un prix chacun
 SELECT * FROM prix_ref ORDER BY item;


-- -------------------------------------------------------------
-- 4. TABLE FINALE (VALEURS RECONSTRUITES)
-- COALESCE renvoie la première valeur non NULL de la liste.
-- NULLIF(x, 0) protège les divisions contre un diviseur nul.
-- Les champs non déductibles (paiement, lieu) sont étiquetés 'Unknown'.
-- -------------------------------------------------------------
DROP TABLE IF EXISTS cafe_final;
CREATE TABLE cafe_final AS
SELECT
    c.transaction_id,
    c.item,

    -- Prix : sinon via le produit (référence), sinon via total / quantité
    COALESCE(
        c.price_per_unit,
        p.prix,
        ROUND(c.total_spent / NULLIF(c.quantity, 0), 2)
    ) AS price_per_unit,

    -- Quantité : déduite de total / prix
    COALESCE(
        c.quantity,
        ROUND(c.total_spent / NULLIF(COALESCE(c.price_per_unit, p.prix), 0))::int
    ) AS quantity,

    -- Total : recalculé = quantité x prix
    COALESCE(
        c.total_spent,
        c.quantity * COALESCE(c.price_per_unit, p.prix)
    ) AS total_spent,

    -- Champs non reconstituables
    COALESCE(c.payment_method, 'Unknown') AS payment_method,
    COALESCE(c.location, 'Unknown')       AS location,
    c.transaction_date
FROM dirty_cafe_sales_clean c
LEFT JOIN prix_ref p ON p.item = c.item;


-- -------------------------------------------------------------
-- CONTRÔLES DE FIABILITÉ
-- -------------------------------------------------------------
-- Volume total conservé
SELECT COUNT(*) FROM cafe_final; 

-- Valeurs manquantes restantes après reconstruction
-- (lignes irrécupérables : quantité ET total absents simultanément)
SELECT
    COUNT(*) FILTER (WHERE price_per_unit IS NULL) AS prix_null,   
    COUNT(*) FILTER (WHERE quantity IS NULL)       AS qte_null,   
    COUNT(*) FILTER (WHERE total_spent IS NULL)    AS total_null
FROM cafe_final;

                       --- ANALYSE------

-- 1 PRODUITS LES PLUS VENDUS ET LES PLUS RENTABLES
-- Enseignement : volume != valeur. Le café domine en unités
-- mais arrive 6e en chiffre d'affaires ; les produits chers
-- (salade, sandwich, smoothie) génèrent l'essentiel du CA.
-- -------------------------------------------------------------
SELECT
    item,
    SUM(quantity)    AS unites_vendues,
    SUM(total_spent) AS chiffre_affaires,
    COUNT(*)         AS nb_transactions
FROM cafe_final
WHERE item IS NOT NULL
GROUP BY item
ORDER BY chiffre_affaires DESC;
 
 
-- -------------------------------------------------------------
-- 2 PANIER MOYEN ET CHIFFRE D'AFFAIRES GLOBAL
-- Le filtre exclut les totaux manquants pour ne pas fausser
-- la moyenne. Panier moyen ~8,93 EUR : plusieurs articles par client.
-- -------------------------------------------------------------
SELECT
    ROUND(AVG(total_spent), 2) AS panier_moyen,
    ROUND(SUM(total_spent), 2) AS ca_total,
    COUNT(*)                   AS nb_transactions
FROM cafe_final
WHERE total_spent IS NOT NULL;
 
 
-- -------------------------------------------------------------
-- 3 RÉPARTITION DES MOYENS DE PAIEMENT
-- SUM(COUNT(*)) OVER () = total général, utilisé pour le pourcentage.
-- 'Unknown' (~32 %) reflète un défaut de saisie, pas un mode de paiement.
-- Sur les paiements connus : répartition équilibrée, sans dominante.
-- -------------------------------------------------------------
SELECT
    payment_method,
    COUNT(*)                                            AS nb_transactions,
    ROUND(SUM(total_spent), 2)                          AS ca,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pourcentage
FROM cafe_final
GROUP BY payment_method
ORDER BY nb_transactions DESC;
 
 
-- -------------------------------------------------------------
-- 4 VENTE SUR PLACE vs À EMPORTER
-- 'Unknown' (~40 %) : lieu non saisi. Sur les ventes localisées :
-- répartition 50/50 et panier moyen quasi identique entre les deux canaux.
-- -------------------------------------------------------------
SELECT
    location,
    COUNT(*)                                            AS nb_transactions,
    ROUND(SUM(total_spent), 2)                          AS ca,
    ROUND(AVG(total_spent), 2)                          AS panier_moyen,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pourcentage
FROM cafe_final
GROUP BY location
ORDER BY nb_transactions DESC;
 
 
-- -------------------------------------------------------------
-- 5. ÉVOLUTION MENSUELLE
-- TO_CHAR(..., 'YYYY-MM') regroupe par mois et garantit le tri chronologique.
-- Résultat plat (+/-5 %) : aucune saisonnalité.
-- -------------------------------------------------------------
SELECT
    TO_CHAR(transaction_date, 'YYYY-MM') AS mois,
    COUNT(*)                             AS nb_transactions,
    SUM(quantity)                        AS unites_vendues,
    ROUND(SUM(total_spent), 2)           AS chiffre_affaires
FROM cafe_final
WHERE transaction_date IS NOT NULL
GROUP BY mois
ORDER BY mois;
 
 
-- -------------------------------------------------------------
-- 6 RÉPARTITION PAR JOUR DE LA SEMAINE
-- EXTRACT(ISODOW ...) : 1 = lundi ... 7 = dimanche, sert au tri.
-- Résultat plat également : aucun effet jour de semaine.
-- Conclusion combinée (5 + 6) : données probablement synthétiques.
-- -------------------------------------------------------------
SELECT
    TRIM(TO_CHAR(transaction_date, 'Day')) AS jour,
    EXTRACT(ISODOW FROM transaction_date)  AS num_jour,
    COUNT(*)                               AS nb_transactions,
    ROUND(SUM(total_spent), 2)             AS chiffre_affaires,
    ROUND(AVG(total_spent), 2)             AS panier_moyen
FROM cafe_final
WHERE transaction_date IS NOT NULL
GROUP BY jour, num_jour
ORDER BY num_jour;
 
 
-- -------------------------------------------------------------
-- 7 CONTRÔLE : CHIFFRE D'AFFAIRES NON VENTILABLE PAR PRODUIT
-- Réconcilie l'écart entre le CA total (~89 096 EUR) et la somme
-- des CA par produit (~80 589 EUR) : ~8 500 EUR de ventes dont le
-- produit est inconnu, donc valorisées mais non rattachables.
-- -------------------------------------------------------------
SELECT
    ROUND(SUM(total_spent), 2) AS ca_produit_inconnu
FROM cafe_final
WHERE item IS NULL
  AND total_spent IS NOT NULL;
 