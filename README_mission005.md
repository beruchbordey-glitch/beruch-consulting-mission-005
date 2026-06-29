# Beruch Consulting — Mission #005 : CaféCo

 Fiabilisation et analyse de 10 000 transactions de caisse sous PostgreSQL : nettoyage d'un jeu de données truffé d'erreurs, reconstruction des valeurs manquantes par règles métier, puis analyse des ventes.
 Cas fictif réalisé dans le cadre d'un défi data portfolio.

## À propos

Beruch Consulting accompagne les entreprises et organisations dans leur transition vers une culture data-driven, en transformant leurs données brutes en décisions stratégiques.
De la donnée à la décision.

Chaque projet de ce portfolio est présenté sous forme de mission client : un contexte, une problématique, des analyses et des recommandations concrètes.


## Le client : CaféCo

CaféCo (café-restaurant fictif) dispose d'un export de données de caisse pour l'année 2023, mais celui-ci est inexploitable en l'état : valeurs manquantes, saisies invalides et incohérences sont présentes dans toutes les colonnes. Avant toute analyse, ces données doivent être fiabilisées. L'enjeu est ensuite d'en tirer une lecture claire de l'activité pour orienter le pilotage commercial.

## Problématique

> Les données de caisse de CaféCo sont truffées d'erreurs. Comment les fiabiliser, puis qu'enseignent-elles sur les ventes , produits phares, panier moyen, habitudes de paiement et de consommation  pour piloter l'activité ?

La mission se décompose en deux volets :

Volet 1  Fiabilité :  Les données sont-elles exploitables ? 
Quelle est l'ampleur des erreurs, et comment les corriger pour obtenir une base fiable ?

Volet 2  Analyse   Une fois les données propres : quels sont les produits les plus vendus et les plus rentables ? 
Quel est le panier moyen ? Quels moyens de paiement dominent ? Observe-t-on des différences entre vente sur place et à emporter, ou dans le temps ?

## Données

- Source : jeu de données public de transactions de café (type Kaggle), utilisé pour simuler le cas CaféCo.
- 10 000 transactions, 8 colonnes : identifiant, produit, quantité, prix unitaire, total dépensé, moyen de paiement, lieu de vente, date.
- Trois formes d'erreurs mélangées dans presque toutes les colonnes : cases vides, et deux marqueurs textuels, 'ERROR' et 'UNKNOWN'.

Ampleur initiale des erreurs (lignes vides + 'ERROR' + 'UNKNOWN') :

| Colonne | Lignes affectées |
| Lieu de vente | 3 961 |
| Moyen de paiement | 3 178 |
| Produit | 969 |
| Prix unitaire | 533 |
| Total dépensé | 502 |
| Quantité | 479 |
| Date | 460 |
| Identifiant de transaction | 0 |

Constat structurant : seules 3 089 transactions sur 10 000 (31 %) sont totalement propres. Supprimer toute ligne contenant une erreur reviendrait à écarter 69 % des données une approche inacceptable. La stratégie retenue est donc de réparer plutôt que de supprimer.

## Outils & compétences mobilisées

| Domaine | Détail |
| SGBD | PostgreSQL (pgAdmin) |
| Préparation / nettoyage | Table de staging en texte brut, neutralisation des marqueurs d'erreur ('NULLIF'), conversion de types ('CAST'), construction par CTE et 'CREATE TABLE AS' |
| Reconstruction | Table de référence tarifaire dérivée des données, imputation par règles métier ('COALESCE', 'LEFT JOIN'), protection contre la division par zéro ('NULLIF') |
| Analyse | Agrégations ('SUM', 'AVG', 'COUNT'), fonction de fenêtrage ('SUM(COUNT(*)) OVER ()') pour les répartitions en pourcentage, fonctions de dates ('TO_CHAR', 'EXTRACT') |

## Démarche

### Volet 1 — Fiabilisation des données

Le nettoyage suit un pipeline en quatre tables, chacune préparant la suivante.

1- Table brute (staging). Le CSV est importé dans une table dont toutes les colonnes sont en 'TEXT'. Ce choix est délibéré : déclarer d'emblée la quantité en entier ou la date en 'date' ferait échouer l'import sur la première valeur 'ERROR'. Une table tout en texte accepte les données telles quelles, sans perte.

2- Table nettoyée. On y neutralise d'abord les trois formes d'erreur (''', 'ERROR', 'UNKNOWN') en les transformant en 'NULL', avant toute conversion de type. Un 'NULL' se convertissant sans erreur vers n'importe quel type, les colonnes sont ensuite typées proprement (quantité en entier, prix et total en décimal, date en 'date'). Cette séparation « nettoyer puis convertir » est la clé qui évite les échecs de cast.

3- Table de référence tarifaire. Une vérification préalable a établi deux propriétés essentielles du jeu de données : chaque produit possède un prix unitaire unique et constant, et la relation total = quantité × prix est vérifiée sur 100 % des lignes complètes. La grille tarifaire est donc extraite directement des données (et non saisie en dur) :

| Produit | Prix unitaire |
| Salad | 5,00 |
| Sandwich | 4,00 |
| Smoothie | 4,00 |
| Cake | 3,00 |
| Juice | 3,00 |
| Coffee | 2,00 |
| Tea | 1,50 |
| Cookie | 1,00 |

4- Table finale reconstruite. Les valeurs manquantes sont comblées par règles métier, en s'appuyant sur la grille tarifaire et la relation arithmétique :
- prix manquant  récupéré via le produit, à défaut recalculé par 'total ÷ quantité' ;
- quantité manquante  déduite par 'total ÷ prix' ;
- total manquant  recalculé par 'quantité × prix' ;
- moyen de paiement et lieu de vente manquants  étiquetés 'Unknown', car aucune information ne permet de les déduire.

Résultat. Les champs reconstituables ont été récupérés à plus de 95 % (prix : 99 %). Il ne subsiste que 23 lignes (0,2 % du jeu) réellement irrécupérables  celles où quantité et total manquaient simultanément, rendant tout calcul impossible.

| Champ | Valeurs manquantes restantes |
| Prix unitaire | 6 |
| Quantité | 23 |
| Total dépensé | 23 |

Ces lignes ont été conservées : leurs autres champs (produit, date) demeurent exploitables, et les agrégats de chiffre d'affaires les ignorent automatiquement.

### Volet 2 — Analyses

1- Produits les plus vendus et les plus rentables.

| Produit | CA (€) | Unités | Transactions |
| Salad | 17 345 | 3 469 | 1 148 |
| Sandwich | 13 716 | 3 429 | 1 131 |
| Smoothie | 13 344 | 3 336 | 1 096 |
| Juice | 10 515 | 3 505 | 1 171 |
| Cake | 10 404 | 3 468 | 1 139 |
| Coffee | 7 072 | 3 536 | 1 165 |
| Tea | 4 961 | 3 307 | 1 089 |
| Cookie | 3 232 | 3 232 | 1 092 |

Enseignement principal : le produit le plus vendu n'est pas le plus rentable. Le café domine en volume (3 536 unités, premier des ventes) mais n'arrive qu'en sixième position en chiffre d'affaires. À volumes comparables, ce sont les produits à prix unitaire élevé (salade, sandwich, smoothie) qui génèrent l'essentiel du CA. Le café attire le trafic ; les plats remplissent la caisse.

À noter : la somme des chiffres d'affaires par produit (80 589 €) est inférieure au CA total (89 096 €). L'écart, soit environ 8 500 €, correspond aux ventes dont le produit n'a pas pu être identifié ; elles sont valorisées (leur montant est connu) mais ne sont rattachables à aucune ligne de ce tableau, et en sont donc exclues (cf. Limites).

2- Panier moyen. Le panier moyen s'établit à 8,93 € sur un chiffre d'affaires total de 89 096 € (9 977 transactions valorisées). Avec des prix unitaires de 1 à 5 €, ce montant indique que le client type achète plusieurs articles par passage plutôt qu'un produit isolé.

3- Moyens de paiement.

| Moyen de paiement | Transactions | Part |
| Unknown | 3 178 | 31,8 % |
| Digital Wallet | 2 291 | 22,9 % |
| Credit Card | 2 273 | 22,7 % |
| Cash | 2 258 | 22,6 % |

La catégorie la plus représentée, 'Unknown' (32 %), n'est pas un résultat commercial mais un constat de qualité de données : pour près d'un tiers des ventes, le moyen de paiement n'a pas été saisi. Sur les paiements connus, les trois modes (numérique, carte, espèces) se partagent le terrain à parts quasi égales, sans dominante.

4- Lieu de consommation.

| Lieu | Transactions | Part | Panier moyen (€) |
| Unknown | 3 961 | 39,6 % | 8,95 |
| Takeaway | 3 022 | 30,2 % | 8,80 |
| In-store | 3 017 | 30,2 % | 9,03 |

Même réserve : 40 % des transactions n'indiquent pas le lieu de vente. Sur les ventes localisées, la répartition est strictement équilibrée entre vente à emporter et sur place, et le panier moyen y est quasi identique (8,80 € contre 9,03 €). Le mode de consommation n'influe donc pas sur le montant dépensé.

5- Dimension temporelle:  L'analyse du chiffre d'affaires par mois (variation de ±5 % seulement, entre 6 644 € et 7 353 €) comme par jour de la semaine (panier moyen compris entre 8,72 € et 9,20 €) ne révèle aucun motif : ni saisonnalité, ni effet du jour de semaine. Cette régularité trop parfaite pour un commerce réel constitue un fort indice de données synthétiques.


## Recommandations pour CaféCo

1. Corriger la saisie en caisse. Près d'un tiers des moyens de paiement et 40 % des lieux de vente ne sont pas enregistrés. Fiabiliser cette saisie est le préalable à toute analyse fine de la clientèle.
2. Capitaliser sur les produits à forte valeur. Salade, sandwich et smoothie sont les véritables moteurs du chiffre d'affaires ; ils méritent une mise en avant prioritaire.
3. Développer la vente additionnelle. Le café génère le trafic le plus important : l'associer systématiquement à un produit à plus forte marge (formule café + viennoiserie ou plat) augmenterait le panier moyen.
4. Traiter les deux canaux à parité. Vente sur place et à emporter pèsent autant et rapportent autant par transaction ; aucun ne doit être négligé dans l'organisation et les investissements.


## Limites des données

- Saisie incomplète : le moyen de paiement (32 % de valeurs absentes) et le lieu de vente (40 %) sont trop lacunaires pour permettre des conclusions solides sur ces dimensions.
- Produit non identifié : environ 8 500 € de chiffre d'affaires (9,5 % du total) proviennent de ventes dont le produit n'a pas pu être reconstitué — le prix unitaire seul ne suffit pas toujours à le déterminer (3 € correspond à Cake ou Juice, 4 € à Sandwich ou Smoothie). Ces transactions sont comptées dans le CA global et le panier moyen, mais ne peuvent être ventilées par produit.
- Granularité limitée : chaque ligne correspond à un produit, sans détail du panier par ticket. Une analyse d'association (produits achetés ensemble) ou une segmentation client nécessiterait des données transactionnelles plus fines.
- Lignes irrécupérables : 23 transactions (0,2 %) conservent un total manquant, faute de pouvoir reconstituer deux inconnues simultanées. Elles sont exclues des calculs de chiffre d'affaires.
- Données probablement synthétiques : l'absence totale de saisonnalité mensuelle comme d'effet hebdomadaire, ainsi que des volumes quasi identiques entre produits, indiquent un jeu généré artificiellement. Les résultats sont donc à lire comme un exercice méthodologique plutôt que comme une réalité de marché.

## Contenu du dépôt


## Auteur

Beruch Ibala
Projet réalisé dans le cadre d'un défi data portfolio (30 jours).

---

Données : jeu de données public de transactions de café. Cas client fictif à but pédagogique.
