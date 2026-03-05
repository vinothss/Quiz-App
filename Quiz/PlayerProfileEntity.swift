//
//  PlayerProfileEntity.swift
//  Quiz
//

import Foundation
import SwiftData

@Model
final class PlayerProfileEntity {
    var name: String
    var normalizedName: String
    var totalPoints: Int = 0
    var totalCorrectAnswers: Int = 0
    var totalIncorrectAnswers: Int = 0
    var gamesPlayed: Int = 0
    var bestScore: Int = 0
    var bestCorrectAnswers: Int = 0
    var bestIncorrectAnswers: Int = 0
    var lastPlayedAt: Date = Date()

    init(
        name: String,
        totalPoints: Int = 0,
        totalCorrectAnswers: Int = 0,
        totalIncorrectAnswers: Int = 0,
        gamesPlayed: Int = 0,
        bestScore: Int = 0,
        bestCorrectAnswers: Int = 0,
        bestIncorrectAnswers: Int = 0,
        lastPlayedAt: Date = .now
    ) {
        self.name = name
        self.normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.totalPoints = totalPoints
        self.totalCorrectAnswers = totalCorrectAnswers
        self.totalIncorrectAnswers = totalIncorrectAnswers
        self.gamesPlayed = gamesPlayed
        self.bestScore = bestScore
        self.bestCorrectAnswers = bestCorrectAnswers
        self.bestIncorrectAnswers = bestIncorrectAnswers
        self.lastPlayedAt = lastPlayedAt
    }
}
