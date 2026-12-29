---
sidebar_position: 2
id: manage-projects
title: Gérer les projets
---

La plupart du travail effectué dans IRIDA Next est effectué dans un projet.

## Voir les projets auxquels vous avez accès {/* #view-projects-you-have-access-to */}

Pour voir les projets personnels, les projets dont vous êtes membre ou l'accès fourni via le partage avec un groupe dont vous êtes membre :

1. Dans la barre latérale gauche, sélectionnez **Projets**. Cela listera tous les projets auxquels vous avez accès
2. Pour voir vos projets personnels, sélectionnez l'onglet **Personnel**

Dans IRIDA Next, vous pouvez créer un projet de différentes manières

## Créer un projet sous l'espace de noms utilisateur

Pour créer un projet sous votre espace de noms utilisateur :

1. Dans la barre latérale gauche, en haut, sélectionnez (**+**) et **Créer un nouveau projet**, ou si vous êtes sur la vue **Projets**, sélectionnez **Nouveau projet**
2. Entrez les détails du projet :
   - Dans le champ **Nom du projet**, entrez le nom du projet. [Voir les limitations pour les noms de projet.](./reserved-names.md)
   - L'**URL du projet** est automatiquement définie sur votre espace de noms utilisateur. Vous pouvez la modifier si vous souhaitez que le projet soit sous un espace de noms différent. Notez que les projets ne peuvent vivre que sous un **espace de noms utilisateur** ou **groupe**.
   - Dans le champ **Chemin**, entrez le chemin vers votre projet. Pour modifier le chemin, entrez d'abord le nom du projet, puis modifiez le chemin.
   - Dans le champ **Description**, entrez une description. Ce champ est optionnel.
3. Sélectionnez **Créer un projet**

## Créer un projet sous un groupe

Pour créer un projet sous l'espace de noms de groupe :

Prérequis :

- Vous devez avoir au moins le rôle Responsable pour le groupe si vous créez un projet sous un groupe

1. Au sein d'un groupe, sélectionnez **Nouveau projet**
2. Entrez les détails du projet :
   - Dans le champ **Nom du projet**, entrez le nom du projet. [Voir les limitations pour les noms de projet.](./reserved-names.md)
   - L'**URL du projet** est automatiquement définie sur l'espace de noms du groupe actuel. Vous pouvez la modifier si vous souhaitez que le projet soit sous un espace de noms différent. Notez que les projets ne peuvent vivre que sous un **espace de noms utilisateur** ou **groupe**.
   - Dans le champ **Chemin**, entrez le chemin vers votre projet. Pour modifier le chemin, entrez d'abord le nom du projet, puis modifiez le chemin.
   - Dans le champ **Description**, entrez une description. Ce champ est optionnel.
3. Sélectionnez **Créer un projet**

## Modifier les détails du projet

Prérequis :

- Vous devez avoir au moins le rôle Responsable pour le projet.

Pour modifier les détails du projet :

1. Sélectionnez le projet que vous souhaitez modifier, puis dans la barre latérale gauche, sélectionnez **Paramètres**
2. Pour mettre à jour le **Nom** ou la **Description** :

   - Dans le champ **Nom du projet**, entrez le nom du projet. [Voir les limitations pour les noms de projet.](./reserved-names.md)
   - Dans le champ **Description**, entrez une description. Ce champ est optionnel.

3. Sélectionnez **Mettre à jour le projet**

## Modifier l'URL du projet

Prérequis :

- Vous devez avoir au moins le rôle Responsable pour le projet.

Pour mettre à jour l'URL du projet :

1. Sélectionnez le projet que vous souhaitez modifier, puis dans la barre latérale gauche, sélectionnez **Paramètres**
2. Dans la section **Paramètres avancés** :

   - Entrez la nouvelle URL pour le projet. Notez que cela pourrait avoir des effets secondaires involontaires.

3. Sélectionnez **Modifier l'URL du projet**

## Voir l'historique du projet

Prérequis :

- Vous devez avoir au moins le rôle Responsable pour le projet.
- Vous devez être un membre direct ou hérité de l'ascendance du projet. Les groupes partagés et leurs membres ne peuvent pas voir l'historique.

Pour voir l'historique d'un projet :

1. Sélectionnez le projet que vous souhaitez modifier, puis dans la barre latérale gauche
2. Sélectionnez **Historique**

Une nouvelle version du projet est créée chaque fois que les informations du projet sont modifiées. Cliquer sur une version dans l'historique du projet affichera les modifications apportées au projet.

## Transférer un projet

Prérequis :

- Vous devez avoir au moins le rôle Responsable pour le groupe vers lequel vous transférez.
- Vous devez avoir au moins le rôle Propriétaire pour le projet que vous transférez.

Pour transférer le projet dans un autre espace de noms :

1. Sélectionnez le projet que vous souhaitez modifier, puis dans la barre latérale gauche, sélectionnez **Paramètres**
2. Dans la section **Paramètres avancés** -> **Transférer le projet** :
   - Sélectionnez le nouvel espace de noms sous lequel vous souhaitez placer le projet. Notez que vous pouvez transférer le projet dans n'importe quel espace de noms auquel vous avez un accès direct ou par partage.
   - Sélectionnez **Transférer le projet**
   - Dans la fenêtre contextuelle, tapez le nom du projet et sélectionnez **Confirmer**

## Supprimer un projet

Prérequis :

- Vous devez avoir au moins le rôle Propriétaire pour le projet.

1. Sélectionnez le projet que vous souhaitez modifier, puis dans la barre latérale gauche, sélectionnez **Paramètres**
2. Dans la section **Paramètres avancés** -> **Supprimer le projet** :
   - Sélectionnez **Supprimer le projet**
   - Dans la fenêtre contextuelle, sélectionnez **Confirmer**
