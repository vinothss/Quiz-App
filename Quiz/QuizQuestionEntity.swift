//
//  QuizQuestionEntity.swift
//  Quiz
//

import Foundation
import SwiftData

@Model
final class QuizQuestionEntity {
    var subject: String
    var difficulty: String
    var prompt: String
    var explanation: String = ""
    var option1: String
    var option2: String
    var option3: String
    var option4: String
    var correctIndex: Int

    init(
        subject: String,
        difficulty: String,
        prompt: String,
        explanation: String = "",
        option1: String,
        option2: String,
        option3: String,
        option4: String,
        correctIndex: Int
    ) {
        self.subject = subject
        self.difficulty = difficulty
        self.prompt = prompt
        self.explanation = explanation
        self.option1 = option1
        self.option2 = option2
        self.option3 = option3
        self.option4 = option4
        self.correctIndex = correctIndex
    }
}
