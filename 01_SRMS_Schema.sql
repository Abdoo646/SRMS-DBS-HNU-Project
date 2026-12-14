/* ============================================================
   Secure Student Records Management System (SRMS)
   Database schema only - SQL Server (T-SQL)

   Classification / clearance levels:
     1 = Unclassified, 2 = Confidential, 3 = Secret, 4 = Top Secret

   Encrypted columns are VARBINARY and are filled with
   EncryptByKey() (AES). Keys are not created in this script.
   ============================================================ */

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF DB_ID(N'SecureSRMS') IS NULL
    CREATE DATABASE SecureSRMS;
GO

USE SecureSRMS;
GO

/* ---------- Users (authentication) ---------- */
CREATE TABLE dbo.Users (
    UserID          INT IDENTITY(1,1) NOT NULL,
    UsernameHash    VARBINARY(32)  NOT NULL,   -- SHA2_256 of LOWER(username), for login lookup
    UsernameEnc     VARBINARY(256) NOT NULL,   -- AES
    PasswordSalt    VARBINARY(16)  NOT NULL,
    [Password]      VARBINARY(256) NOT NULL,   -- AES over the salted SHA2_512 hash
    [Role]          NVARCHAR(20)   NOT NULL,
    ClearanceLevel  INT            NOT NULL,
    CONSTRAINT PK_Users PRIMARY KEY (UserID),
    CONSTRAINT UQ_Users_UsernameHash UNIQUE (UsernameHash),
    CONSTRAINT CK_Users_Role CHECK ([Role] IN (N'Admin', N'Instructor', N'TA', N'Student', N'Guest')),
    CONSTRAINT CK_Users_Clearance CHECK (ClearanceLevel BETWEEN 1 AND 4)
);
GO

/* ---------- Student (Confidential) ---------- */
CREATE TABLE dbo.Student (
    StudentID         INT IDENTITY(1,1) NOT NULL,  -- internal surrogate key
    StudentNumberEnc  VARBINARY(256) NOT NULL,     -- AES: university ID (uniqueness checked in procedures)
    UserID            INT            NULL,
    FullName          NVARCHAR(100)  NOT NULL,
    Email             NVARCHAR(100)  NOT NULL,
    PhoneEnc          VARBINARY(256) NULL,         -- AES
    DOB               DATE           NULL,
    Department        NVARCHAR(50)   NOT NULL,
    ClearanceLevel    INT            NOT NULL CONSTRAINT DF_Student_Clearance DEFAULT 2,
    CONSTRAINT PK_Student PRIMARY KEY (StudentID),
    CONSTRAINT UQ_Student_Email UNIQUE (Email),
    CONSTRAINT FK_Student_Users FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT CK_Student_Clearance CHECK (ClearanceLevel BETWEEN 1 AND 4)
);
GO

CREATE UNIQUE INDEX UX_Student_UserID ON dbo.Student (UserID) WHERE UserID IS NOT NULL;
GO

/* ---------- Instructor (Confidential) ---------- */
CREATE TABLE dbo.Instructor (
    InstructorID    INT IDENTITY(1,1) NOT NULL,
    UserID          INT           NULL,
    FullName        NVARCHAR(100) NOT NULL,
    Email           NVARCHAR(100) NOT NULL,
    ClearanceLevel  INT           NOT NULL CONSTRAINT DF_Instructor_Clearance DEFAULT 3,
    CONSTRAINT PK_Instructor PRIMARY KEY (InstructorID),
    CONSTRAINT UQ_Instructor_Email UNIQUE (Email),
    CONSTRAINT FK_Instructor_Users FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT CK_Instructor_Clearance CHECK (ClearanceLevel BETWEEN 1 AND 4)
);
GO

CREATE UNIQUE INDEX UX_Instructor_UserID ON dbo.Instructor (UserID) WHERE UserID IS NOT NULL;
GO

/* ---------- Course (Unclassified) ---------- */
CREATE TABLE dbo.Course (
    CourseID        INT IDENTITY(1,1) NOT NULL,
    CourseName      NVARCHAR(100) NOT NULL,
    [Description]   NVARCHAR(MAX) NULL,
    PublicInfo      NVARCHAR(MAX) NULL,        -- visible to Guest
    Classification  INT           NOT NULL CONSTRAINT DF_Course_Class DEFAULT 1,
    CONSTRAINT PK_Course PRIMARY KEY (CourseID),
    CONSTRAINT CK_Course_Class CHECK (Classification BETWEEN 1 AND 4)
);
GO

/* ---------- Enrollment (students in courses) ---------- */
CREATE TABLE dbo.Enrollment (
    StudentID  INT NOT NULL,
    CourseID   INT NOT NULL,
    CONSTRAINT PK_Enrollment PRIMARY KEY (StudentID, CourseID),
    CONSTRAINT FK_Enrollment_Student FOREIGN KEY (StudentID) REFERENCES dbo.Student (StudentID),
    CONSTRAINT FK_Enrollment_Course FOREIGN KEY (CourseID) REFERENCES dbo.Course (CourseID)
);
GO

/* ---------- Course assignment (Instructors and TAs) ---------- */
CREATE TABLE dbo.CourseAssignment (
    UserID    INT NOT NULL,
    CourseID  INT NOT NULL,
    CONSTRAINT PK_CourseAssignment PRIMARY KEY (UserID, CourseID),
    CONSTRAINT FK_CourseAssignment_Users FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT FK_CourseAssignment_Course FOREIGN KEY (CourseID) REFERENCES dbo.Course (CourseID)
);
GO

/* ---------- Grades (Secret) ---------- */
CREATE TABLE dbo.Grades (
    GradeID         INT IDENTITY(1,1) NOT NULL,
    StudentID       INT            NOT NULL,
    CourseID        INT            NOT NULL,
    GradeValueEnc   VARBINARY(256) NOT NULL,   -- AES over DECIMAL(5,2)
    DateEntered     DATETIME       NOT NULL CONSTRAINT DF_Grades_Date DEFAULT GETDATE(),
    IsPublished     BIT            NOT NULL CONSTRAINT DF_Grades_Published DEFAULT 0,
    Classification  INT            NOT NULL CONSTRAINT DF_Grades_Class DEFAULT 3,
    CONSTRAINT PK_Grades PRIMARY KEY (GradeID),
    CONSTRAINT FK_Grades_Enrollment FOREIGN KEY (StudentID, CourseID)
        REFERENCES dbo.Enrollment (StudentID, CourseID),
    CONSTRAINT CK_Grades_Class CHECK (Classification BETWEEN 1 AND 4)
);
GO

/* ---------- Attendance (Secret) ---------- */
CREATE TABLE dbo.Attendance (
    AttendanceID    INT IDENTITY(1,1) NOT NULL,
    StudentID       INT      NOT NULL,
    CourseID        INT      NOT NULL,
    [Status]        BIT      NOT NULL,         -- 1 = present, 0 = absent
    DateRecorded    DATETIME NOT NULL CONSTRAINT DF_Attendance_Date DEFAULT GETDATE(),
    Classification  INT      NOT NULL CONSTRAINT DF_Attendance_Class DEFAULT 3,
    CONSTRAINT PK_Attendance PRIMARY KEY (AttendanceID),
    CONSTRAINT FK_Attendance_Enrollment FOREIGN KEY (StudentID, CourseID)
        REFERENCES dbo.Enrollment (StudentID, CourseID),
    CONSTRAINT CK_Attendance_Class CHECK (Classification BETWEEN 1 AND 4)
);
GO

/* ---------- Role requests (Part B) ---------- */
CREATE TABLE dbo.RoleRequests (
    RequestID      INT IDENTITY(1,1) NOT NULL,
    UserID         INT           NOT NULL,
    CurrentRole    NVARCHAR(20)  NOT NULL,
    RequestedRole  NVARCHAR(20)  NOT NULL,
    Reason         NVARCHAR(500) NOT NULL,
    Comments       NVARCHAR(500) NULL,
    [Status]       NVARCHAR(10)  NOT NULL CONSTRAINT DF_RoleRequests_Status DEFAULT N'Pending',
    DateSubmitted  DATETIME      NOT NULL CONSTRAINT DF_RoleRequests_Date DEFAULT GETDATE(),
    ReviewedBy     INT           NULL,
    ReviewedAt     DATETIME      NULL,
    CONSTRAINT PK_RoleRequests PRIMARY KEY (RequestID),
    CONSTRAINT FK_RoleRequests_User FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT FK_RoleRequests_Reviewer FOREIGN KEY (ReviewedBy) REFERENCES dbo.Users (UserID),
    CONSTRAINT CK_RoleRequests_Current CHECK (CurrentRole IN (N'Student', N'TA')),
    CONSTRAINT CK_RoleRequests_Requested CHECK (RequestedRole IN (N'TA', N'Instructor')),
    CONSTRAINT CK_RoleRequests_Different CHECK (CurrentRole <> RequestedRole),
    CONSTRAINT CK_RoleRequests_Status CHECK ([Status] IN (N'Pending', N'Approved', N'Denied'))
);
GO

/* Only one pending request per user */
CREATE UNIQUE INDEX UX_RoleRequests_OnePending
    ON dbo.RoleRequests (UserID) WHERE [Status] = N'Pending';
GO
